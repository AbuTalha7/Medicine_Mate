enum AiAssistantCategory { appSupport, clinical, unknown }

enum AiAssistantStatus { available, unavailable, rejected, timeout }

class AiAssistantRequest {
  final String message;
  final AiAssistantCategory category;
  final String appVersion;

  const AiAssistantRequest({
    required this.message,
    required this.category,
    required this.appVersion,
  });

  Map<String, dynamic> toJson() => {
    'message': message,
    'category': category.name,
    'appVersion': appVersion,
  };
}

class AiAssistantResponse {
  final AiAssistantStatus status;
  final String text;
  final String? source;

  const AiAssistantResponse({
    required this.status,
    required this.text,
    this.source,
  });
}

abstract class AiAssistantService {
  Future<AiAssistantResponse> send(AiAssistantRequest request);
}

class AiAssistantNetworkException implements Exception {
  final String message;

  const AiAssistantNetworkException(this.message);
}

class UnavailableAiAssistantService implements AiAssistantService {
  const UnavailableAiAssistantService();

  @override
  Future<AiAssistantResponse> send(AiAssistantRequest request) async =>
      const AiAssistantResponse(
        status: AiAssistantStatus.unavailable,
        text: 'The secure assistant backend is not configured. Clinical answers are unavailable.',
      );
}

class LocalMedicineMateSupportService implements AiAssistantService {
  const LocalMedicineMateSupportService();

  @override
  Future<AiAssistantResponse> send(AiAssistantRequest request) async {
    if (request.category != AiAssistantCategory.appSupport) {
      return const AiAssistantResponse(
        status: AiAssistantStatus.rejected,
        text: 'This question requires a configured clinical backend. I cannot provide medication advice.',
      );
    }
    final message = request.message.toLowerCase();
    final text = switch (message) {
      _
          when message.contains('add medicine') ||
              message.contains('add a medicine') =>
        'Open Home and tap Add Medicine. Enter the name, dosage, schedule, and stock, then save.',
      _ when message.contains('history') =>
        'Open History to review recorded dose logs grouped by day.',
      _ when message.contains('prescription') =>
        'Open Prescription Vault to add, review, or edit a prescription.',
      _ when message.contains('refill') =>
        'Open Inventory and use the refill action for a medicine.',
      _ when message.contains('notification') =>
        'Open Settings to review reminder and notification preferences.',
      _ when message.contains('settings') => 'Open Settings to review account, reminder, appearance, and data options.',
      _ => 'That app-support question is not covered by the verified local help text.',
    };
    return AiAssistantResponse(
      status: AiAssistantStatus.available,
      text: text,
      source: 'MedicineMate verified app documentation',
    );
  }
}
