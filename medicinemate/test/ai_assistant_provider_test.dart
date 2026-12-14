import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/providers/ai_assistant_provider.dart';
import 'package:medicinemate/services/ai_assistant_service.dart';

void main() {
  test('clinical questions are rejected before service access', () async {
    final service = _CountingAssistantService();
    final provider = AiAssistantProvider(service: service);

    final response = await provider.send('Can I change my dose?');

    expect(response?.status, AiAssistantStatus.rejected);
    expect(service.calls, 0);
    expect(response?.text, contains('pharmacist or clinician'));
  });

  test('app support request contains only minimized contract fields', () async {
    final service = _RecordingAssistantService();
    final provider = AiAssistantProvider(service: service);

    await provider.send('How do I add a medicine?');

    expect(service.request?.toJson().keys, {
      'message',
      'category',
      'appVersion',
    });
    expect(service.request?.category, AiAssistantCategory.appSupport);
  });

  test('timeout retries once and returns a successful response', () async {
    final service = _RetryAssistantService();
    final provider = AiAssistantProvider(
      service: service,
      timeout: const Duration(milliseconds: 100),
      minimumRequestInterval: Duration.zero,
    );

    final response = await provider.send('How do I view history?');

    expect(service.calls, 2);
    expect(response?.status, AiAssistantStatus.available);
  });

  test(
    'persistent service failure becomes a safe unavailable response',
    () async {
      final provider = AiAssistantProvider(
        service: _FailingAssistantService(),
        minimumRequestInterval: Duration.zero,
      );

      final response = await provider.send('How do I add a prescription?');

      expect(response?.status, AiAssistantStatus.unavailable);
      expect(response?.text, contains('unavailable'));
    },
  );

  test('rate limit prevents repeated requests', () async {
    var now = DateTime(2026, 12, 14, 10);
    final provider = AiAssistantProvider(
      service: const LocalMedicineMateSupportService(),
      minimumRequestInterval: const Duration(seconds: 2),
      clock: () => now,
    );

    await provider.send('How do I view history?');
    final response = await provider.send('How do I add a medicine?');

    expect(response, isNull);
    expect(provider.error, 'Please wait before sending another question.');
  });

  test(
    'local app support response is sourced from verified documentation',
    () async {
      final provider = AiAssistantProvider(
        service: const LocalMedicineMateSupportService(),
        minimumRequestInterval: Duration.zero,
      );

      final response = await provider.send('How do I view history?');

      expect(response?.status, AiAssistantStatus.available);
      expect(response?.source, 'MedicineMate verified app documentation');
    },
  );
}

class _CountingAssistantService implements AiAssistantService {
  int calls = 0;

  @override
  Future<AiAssistantResponse> send(AiAssistantRequest request) async {
    calls++;
    return const AiAssistantResponse(
      status: AiAssistantStatus.available,
      text: 'Response',
    );
  }
}

class _RecordingAssistantService implements AiAssistantService {
  AiAssistantRequest? request;

  @override
  Future<AiAssistantResponse> send(AiAssistantRequest request) async {
    this.request = request;
    return const AiAssistantResponse(
      status: AiAssistantStatus.available,
      text: 'Response',
    );
  }
}

class _RetryAssistantService implements AiAssistantService {
  int calls = 0;

  @override
  Future<AiAssistantResponse> send(AiAssistantRequest request) async {
    calls++;
    if (calls == 1) throw TimeoutException('Timed out.');
    return const AiAssistantResponse(
      status: AiAssistantStatus.available,
      text: 'Retry succeeded',
    );
  }
}

class _FailingAssistantService implements AiAssistantService {
  @override
  Future<AiAssistantResponse> send(AiAssistantRequest request) async {
    throw const AiAssistantNetworkException('Network unavailable.');
  }
}
