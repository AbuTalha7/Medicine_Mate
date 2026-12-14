enum OcrConfidence { low, medium, high }

class PrescriptionOcrCandidate {
  final String? medicineName;
  final String? strength;
  final String? frequency;
  final String? duration;
  final String? instructions;
  final Set<String> uncertainFields;

  const PrescriptionOcrCandidate({
    required this.medicineName,
    required this.strength,
    required this.frequency,
    required this.duration,
    required this.instructions,
    required this.uncertainFields,
  });

  bool get hasAnyExtractedField =>
      medicineName != null ||
      strength != null ||
      frequency != null ||
      duration != null ||
      instructions != null;
}

class PrescriptionOcrResult {
  final String rawText;
  final List<PrescriptionOcrCandidate> candidates;
  final OcrConfidence confidence;

  const PrescriptionOcrResult({
    required this.rawText,
    required this.candidates,
    required this.confidence,
  });

  bool get hasExtractedCandidates => candidates.isNotEmpty;
}
