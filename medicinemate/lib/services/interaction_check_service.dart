import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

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

class OpenFdaInteractionService implements InteractionCheckService {
  static const sourceName = 'FDA openFDA Drug Labels';
  static const sourceUrl = 'https://api.fda.gov/drug/label/';

  final http.Client _client;
  final Uri _baseUri;
  final Duration timeout;
  final Map<String, _DrugLabel> _cache = {};

  OpenFdaInteractionService({
    http.Client? client,
    Uri? baseUri,
    this.timeout = const Duration(seconds: 12),
  }) : _client = client ?? http.Client(),
       _baseUri = baseUri ?? Uri.parse('https://api.fda.gov');

  @override
  Future<InteractionCheckResult> check(List<String> medicineNames) async {
    final names = _normalizeNames(medicineNames);
    if (names.length < 2) {
      return const InteractionCheckResult(
        status: InteractionLookupStatus.unavailable,
        findings: [],
        message: 'Select at least two recognized medicines.',
      );
    }

    final labels = <String, _DrugLabel>{};
    for (final name in names) {
      try {
        final label = await _fetchLabel(name).timeout(timeout);
        if (label == null) {
          return InteractionCheckResult(
            status: InteractionLookupStatus.unknownMedicine,
            findings: const [],
            message:
                '“$name” was not found in the FDA drug-label dataset. '
                'This lookup does not verify that the medicine is safe or has no interactions.',
            sourceName: sourceName,
            sourceUrl: sourceUrl,
          );
        }
        labels[name] = label;
      } on TimeoutException {
        return const InteractionCheckResult(
          status: InteractionLookupStatus.networkFailure,
          findings: [],
          message:
              'The FDA source timed out. Try again; no result was inferred.',
          sourceName: sourceName,
          sourceUrl: sourceUrl,
        );
      } on http.ClientException {
        return const InteractionCheckResult(
          status: InteractionLookupStatus.networkFailure,
          findings: [],
          message: 'The FDA source could not be reached. Try again; no result was inferred.',
          sourceName: sourceName,
          sourceUrl: sourceUrl,
        );
      } on FormatException {
        return const InteractionCheckResult(
          status: InteractionLookupStatus.unsupported,
          findings: [],
          message: 'The FDA source returned unsupported data. No interaction result was inferred.',
          sourceName: sourceName,
          sourceUrl: sourceUrl,
        );
      } on _UnsupportedSourceException {
        return const InteractionCheckResult(
          status: InteractionLookupStatus.unsupported,
          findings: [],
          message: 'The FDA source rejected or does not support this lookup. No interaction result was inferred.',
          sourceName: sourceName,
          sourceUrl: sourceUrl,
        );
      }
    }

    final findings = <InteractionFinding>[];
    for (var firstIndex = 0; firstIndex < names.length; firstIndex++) {
      for (
        var secondIndex = firstIndex + 1;
        secondIndex < names.length;
        secondIndex++
      ) {
        final first = names[firstIndex];
        final second = names[secondIndex];
        final firstLabel = labels[first];
        final secondLabel = labels[second];
        if (firstLabel == null || secondLabel == null) continue;
        final matched = _findMentions(firstLabel, secondLabel, first, second);
        if (matched != null) {
          findings.add(
            InteractionFinding(
              medicines: [first, second],
              severity: InteractionSeverity.unknown,
              description: matched,
              sourceName: sourceName,
              sourceUrl: sourceUrl,
            ),
          );
        }
      }
    }

    return InteractionCheckResult(
      status: InteractionLookupStatus.available,
      findings: List.unmodifiable(findings),
      message: findings.isEmpty
          ? 'No pairwise interaction text was found in the available FDA labels. This is not a guarantee that no interaction exists.'
          : 'FDA label text may mention a pairwise interaction. Severity is not established by this lookup.',
      sourceName: sourceName,
      sourceUrl: sourceUrl,
    );
  }

  Future<_DrugLabel?> _fetchLabel(String medicineName) async {
    final cached = _cache[medicineName];
    if (cached != null) return cached;

    final escaped = medicineName.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
    final search =
        'openfda.generic_name:"$escaped" OR openfda.brand_name:"$escaped" OR openfda.substance_name:"$escaped"';
    final uri = _baseUri.replace(
      path: _baseUri.path.endsWith('/')
          ? '${_baseUri.path}drug/label.json'
          : '${_baseUri.path}/drug/label.json',
      queryParameters: {'search': search, 'limit': '1'},
    );
    final response = await _client.get(uri);
    if (response.statusCode == 404) return null;
    if (response.statusCode == 429) {
      throw http.ClientException('The FDA source rate limit was reached.');
    }
    if (response.statusCode == 401 ||
        response.statusCode == 403 ||
        response.statusCode == 400) {
      throw const _UnsupportedSourceException();
    }
    if (response.statusCode >= 500) {
      throw http.ClientException('The FDA source is temporarily unavailable.');
    }
    if (response.statusCode != 200) {
      throw http.ClientException(
        'Unexpected FDA source status ${response.statusCode}.',
      );
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Unsupported FDA response.');
    }
    final results = decoded['results'];
    if (results is! List || results.isEmpty) return null;
    final first = results.first;
    if (first is! Map) throw const FormatException('Unsupported FDA result.');
    final map = first.map((key, value) => MapEntry(key.toString(), value));
    final openFda = map['openfda'];
    final normalizedNames = <String>{medicineName.toLowerCase()};
    if (openFda is Map) {
      for (final field in const [
        'generic_name',
        'brand_name',
        'substance_name',
      ]) {
        final values = openFda[field];
        if (values is List) {
          for (final value in values.whereType<String>()) {
            normalizedNames.add(value.trim().toLowerCase());
          }
        }
      }
    }
    final interactionText = _stringValues(map['drug_interactions']).join('\n');
    final label = _DrugLabel(
      normalizedNames: normalizedNames,
      interactionText: interactionText,
    );
    _cache[medicineName] = label;
    return label;
  }

  String? _findMentions(
    _DrugLabel first,
    _DrugLabel second,
    String firstName,
    String secondName,
  ) {
    final firstMentionsSecond = _containsMedicineName(
      first.interactionText,
      second.normalizedNames,
    );
    final secondMentionsFirst = _containsMedicineName(
      second.interactionText,
      first.normalizedNames,
    );
    if (!firstMentionsSecond && !secondMentionsFirst) return null;
    final sourceText = firstMentionsSecond
        ? first.interactionText
        : second.interactionText;
    final sentence = _extractRelevantSentence(
      sourceText,
      secondMentionsFirst ? firstName : secondName,
    );
    return 'A label section mentions $firstName with $secondName. '
        '$sentence Severity was not provided by the label source.';
  }

  bool _containsMedicineName(
    String interactionText,
    Set<String> normalizedNames,
  ) {
    final text = interactionText.toLowerCase();
    return normalizedNames.any(
      (name) => name.isNotEmpty && text.contains(name),
    );
  }

  String _extractRelevantSentence(String text, String medicineName) {
    final compact = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compact.isEmpty) return '';
    final sentences = compact.split(RegExp(r'(?<=[.!?])\s+'));
    for (final sentence in sentences) {
      if (sentence.toLowerCase().contains(medicineName.toLowerCase())) {
        return sentence;
      }
    }
    final excerptLength = compact.length < 300 ? compact.length : 300;
    return '${compact.substring(0, excerptLength)}${compact.length > 300 ? '...' : ''}';
  }

  List<String> _stringValues(dynamic value) {
    if (value is String) return [value];
    if (value is List) return value.whereType<String>().toList();
    return const [];
  }

  List<String> _normalizeNames(List<String> names) {
    final result = <String>[];
    final seen = <String>{};
    for (final name in names) {
      final normalized = name.trim();
      final key = normalized.toLowerCase();
      if (normalized.isNotEmpty && seen.add(key)) result.add(normalized);
    }
    return result;
  }
}

class _DrugLabel {
  final Set<String> normalizedNames;
  final String interactionText;

  const _DrugLabel({
    required this.normalizedNames,
    required this.interactionText,
  });
}

class _UnsupportedSourceException implements Exception {
  const _UnsupportedSourceException();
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
