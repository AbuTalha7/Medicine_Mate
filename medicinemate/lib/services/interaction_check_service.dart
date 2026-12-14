enum InteractionLookupStatus {
  available,
  unavailable,
  unknownMedicine,
  networkFailure,
  unsupported,
}

enum InteractionSeverity { severe, moderate, minor, unknown }

class InteractionFinding {
  final List<String> medicines;
  final InteractionSeverity severity;
  final String description;
  final String sourceName;
  final String sourceUrl;

  const InteractionFinding({
    required this.medicines,
    required this.severity,
    required this.description,
    required this.sourceName,
    required this.sourceUrl,
  });
}

class InteractionCheckResult {
  final InteractionLookupStatus status;
  final List<InteractionFinding> findings;
  final String message;
  final String? sourceName;
  final String? sourceUrl;

  const InteractionCheckResult({
    required this.status,
    required this.findings,
    required this.message,
    this.sourceName,
    this.sourceUrl,
  });

  bool get hasFindings => findings.isNotEmpty;
}

abstract class InteractionCheckService {
  Future<InteractionCheckResult> check(List<String> medicineNames);
}

class UnavailableInteractionService implements InteractionCheckService {
  const UnavailableInteractionService();

  @override
  Future<InteractionCheckResult> check(List<String> medicineNames) async {
    return const InteractionCheckResult(
      status: InteractionLookupStatus.unavailable,
      findings: [],
      message: 'A verified interaction source is not configured. No interaction result can be reported.',
      sourceName: 'NLM RxNav',
      sourceUrl: 'https://rxnav.nlm.nih.gov/',
    );
  }
}
