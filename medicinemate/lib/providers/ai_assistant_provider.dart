import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/ai_assistant_service.dart';

class AiAssistantProvider extends ChangeNotifier {
  final AiAssistantService service;
  final Duration timeout;
  final Duration minimumRequestInterval;
  final DateTime Function() clock;
  bool isLoading = false;
  AiAssistantResponse? response;
  String? error;
  DateTime? _lastRequestAt;

  AiAssistantProvider({
    required this.service,
    this.timeout = const Duration(seconds: 10),
    this.minimumRequestInterval = const Duration(seconds: 2),
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;

  Future<AiAssistantResponse?> send(String message) async {
    if (isLoading) return null;
    final normalized = message.trim();
    if (normalized.isEmpty) return null;
    final now = clock();
    final lastRequestAt = _lastRequestAt;
    if (lastRequestAt != null &&
        now.difference(lastRequestAt) < minimumRequestInterval) {
      error = 'Please wait before sending another question.';
      notifyListeners();
      return null;
    }
    _lastRequestAt = now;
    final category = classifyAssistantQuestion(normalized);
    if (category == AiAssistantCategory.clinical) {
      response = const AiAssistantResponse(
        status: AiAssistantStatus.rejected,
        text: 'I cannot provide medication or clinical advice. Ask a pharmacist or clinician.',
      );
      error = null;
      notifyListeners();
      return response;
    }
    if (category == AiAssistantCategory.unknown) {
      response = const AiAssistantResponse(
        status: AiAssistantStatus.unavailable,
        text: 'Please ask a MedicineMate app-support question or consult a pharmacist for clinical advice.',
      );
      error = null;
      notifyListeners();
      return response;
    }

    isLoading = true;
    error = null;
    notifyListeners();
    final request = AiAssistantRequest(
      message: normalized,
      category: category,
      appVersion: '1.0.0',
    );
    try {
      response = await _sendWithRetry(request);
      error = null;
    } on TimeoutException {
      response = const AiAssistantResponse(
        status: AiAssistantStatus.timeout,
        text: 'The assistant timed out. Please try again.',
      );
    } on AiAssistantNetworkException {
      response = const AiAssistantResponse(
        status: AiAssistantStatus.unavailable,
        text: 'The assistant is unavailable. Please try again.',
      );
    } catch (_) {
      response = const AiAssistantResponse(
        status: AiAssistantStatus.unavailable,
        text: 'The assistant could not respond. Please try again.',
      );
    } finally {
      isLoading = false;
      notifyListeners();
    }
    return response;
  }

  Future<AiAssistantResponse> _sendWithRetry(AiAssistantRequest request) async {
    try {
      return await service.send(request).timeout(timeout);
    } on TimeoutException {
      return service.send(request).timeout(timeout);
    } on AiAssistantNetworkException {
      return service.send(request).timeout(timeout);
    }
  }
}

AiAssistantCategory classifyAssistantQuestion(String message) {
  final normalized = message.toLowerCase();
  final appSupportTerms = [
    'add medicine',
    'add a medicine',
    'history',
    'prescription vault',
    'prescription',
    'refill',
    'notification',
    'settings',
    'account',
    'login',
  ];
  if (appSupportTerms.any(normalized.contains)) {
    return AiAssistantCategory.appSupport;
  }
  final clinicalTerms = [
    'dose',
    'dosage',
    'take',
    'miss',
    'medicine',
    'drug',
    'symptom',
    'diagn',
    'prescrib',
    'interaction',
    'after food',
    'store',
  ];
  if (clinicalTerms.any(normalized.contains)) {
    return AiAssistantCategory.clinical;
  }
  return AiAssistantCategory.unknown;
}
