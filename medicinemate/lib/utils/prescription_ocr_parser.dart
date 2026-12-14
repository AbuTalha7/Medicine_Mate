import '../models/prescription_ocr_result.dart';

final _strengthPattern = RegExp(
  r'\b\d+(?:[.,]\d+)?\s*(?:mg|mcg|µg|ug|g|ml|iu|%)\b',
  caseSensitive: false,
);
final _frequencyPattern = RegExp(
  r'\b(?:once|twice|three times)\s+(?:daily|a day)\b|'
  r'\b(?:1x|2x|3x)\s*(?:daily|a day)\b|'
  r'\b(?:q\d+h|qd|bid|tid)\b',
  caseSensitive: false,
);
final _durationPattern = RegExp(
  r'\b(?:for\s+)?\d+\s*(?:day|days|week|weeks|month|months)\b',
  caseSensitive: false,
);
final _instructionPattern = RegExp(
  r'\b(?:after|before)\s+(?:food|meal|meals)\b|'
  r'\b(?:with|without)\s+(?:food|water)\b|'
  r'\bat bedtime\b|\bas needed\b|\bon an empty stomach\b',
  caseSensitive: false,
);

PrescriptionOcrResult parsePrescriptionOcrText(String text) {
  final rawText = text.trim();
  if (rawText.isEmpty) {
    return const PrescriptionOcrResult(
      rawText: '',
      candidates: [],
      confidence: OcrConfidence.low,
    );
  }

  final candidates = <PrescriptionOcrCandidate>[];
  for (final line in rawText.split(RegExp(r'\r?\n'))) {
    final normalized = line.trim();
    if (normalized.isEmpty) continue;
    final strength = _match(_strengthPattern, normalized);
    final frequency = _match(_frequencyPattern, normalized);
    final duration = _match(
      _durationPattern,
      normalized,
    )?.replaceFirst(RegExp(r'^for\s+', caseSensitive: false), '');
    final instructions = _match(_instructionPattern, normalized);
    if (strength == null &&
        frequency == null &&
        duration == null &&
        instructions == null) {
      continue;
    }

    final name = _extractMedicineName(
      normalized,
      strength: strength,
      frequency: frequency,
    );
    final uncertainFields = <String>{
      if (name == null) 'medicine name',
      if (strength == null) 'strength',
      if (frequency == null) 'frequency',
      if (duration == null) 'duration',
      if (instructions == null) 'instructions',
    };
    candidates.add(
      PrescriptionOcrCandidate(
        medicineName: name,
        strength: strength,
        frequency: frequency,
        duration: duration,
        instructions: instructions,
        uncertainFields: uncertainFields,
      ),
    );
  }

  final confidence = candidates.isEmpty
      ? OcrConfidence.low
      : candidates.every(
          (candidate) =>
              candidate.medicineName != null &&
              candidate.strength != null &&
              candidate.frequency != null,
        )
      ? OcrConfidence.high
      : candidates.any(
          (candidate) =>
              candidate.medicineName != null &&
              (candidate.strength != null || candidate.frequency != null),
        )
      ? OcrConfidence.medium
      : OcrConfidence.low;

  return PrescriptionOcrResult(
    rawText: rawText,
    candidates: List.unmodifiable(candidates),
    confidence: confidence,
  );
}

String? _match(RegExp pattern, String text) {
  final match = pattern.firstMatch(text);
  return match?.group(0)?.trim();
}

String? _extractMedicineName(
  String line, {
  required String? strength,
  required String? frequency,
}) {
  var candidate = line;
  final matchPositions = [
    if (strength != null) line.toLowerCase().indexOf(strength.toLowerCase()),
    if (frequency != null) line.toLowerCase().indexOf(frequency.toLowerCase()),
  ].where((position) => position >= 0).toList();
  if (matchPositions.isNotEmpty) {
    candidate = line.substring(
      0,
      matchPositions.reduce((a, b) => a < b ? a : b),
    );
  }
  candidate = candidate
      .replaceFirst(
        RegExp(
          r'^(?:take|rx|tab(?:let)?|cap(?:sule)?|syrup|solution)\s*',
          caseSensitive: false,
        ),
        '',
      )
      .replaceFirst(RegExp(r'^\d+[.)]\s*'), '')
      .replaceAll(RegExp(r'[:;,-]+$'), '')
      .trim();
  return candidate.isEmpty ? null : candidate;
}
