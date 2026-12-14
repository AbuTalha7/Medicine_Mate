import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medicinemate/providers/interaction_checker_provider.dart';
import 'package:medicinemate/services/interaction_check_service.dart';

void main() {
  test('positive interaction result preserves source attribution', () async {
    final provider = InteractionCheckerProvider(
      service: _FakeInteractionService(
        const InteractionCheckResult(
          status: InteractionLookupStatus.available,
          findings: [
            InteractionFinding(
              medicines: ['A', 'B'],
              severity: InteractionSeverity.moderate,
              description: 'Source-provided interaction detail.',
              sourceName: 'Test source',
              sourceUrl: 'https://example.test/source',
            ),
          ],
          message: 'Interaction records returned.',
          sourceName: 'Test source',
          sourceUrl: 'https://example.test/source',
        ),
      ),
    );

    await provider.check(['A', 'B']);

    expect(
      provider.result?.findings.single.severity,
      InteractionSeverity.moderate,
    );
    expect(provider.result?.sourceName, 'Test source');
    expect(provider.error, isNull);
  });

  test(
    'negative result is not converted into a no-interaction guarantee',
    () async {
      final provider = InteractionCheckerProvider(
        service: _FakeInteractionService(
          const InteractionCheckResult(
            status: InteractionLookupStatus.available,
            findings: [],
            message: 'No interaction records returned.',
          ),
        ),
      );

      await provider.check(['A', 'B']);

      expect(provider.result?.status, InteractionLookupStatus.available);
      expect(provider.result?.hasFindings, isFalse);
    },
  );

  test('unknown, network, and unsupported statuses remain distinct', () async {
    for (final status in [
      InteractionLookupStatus.unknownMedicine,
      InteractionLookupStatus.networkFailure,
      InteractionLookupStatus.unsupported,
    ]) {
      final provider = InteractionCheckerProvider(
        service: _FakeInteractionService(
          InteractionCheckResult(
            status: status,
            findings: const [],
            message: 'Status detail.',
          ),
        ),
      );
      await provider.check(['A', 'B']);
      expect(provider.result?.status, status);
      expect(provider.error, isNull);
    }
  });

  test('service exceptions become a friendly retry state', () async {
    final provider = InteractionCheckerProvider(
      service: _ThrowingInteractionService(),
    );

    await provider.check(['A', 'B']);

    expect(provider.result, isNull);
    expect(provider.error, 'The interaction lookup failed. Please try again.');
  });

  test(
    'default service reports unavailable rather than a clinical result',
    () async {
      final provider = InteractionCheckerProvider(
        service: const UnavailableInteractionService(),
      );

      await provider.check(['A', 'B']);

      expect(provider.result?.status, InteractionLookupStatus.unavailable);
      expect(provider.result?.findings, isEmpty);
      expect(provider.result?.sourceName, 'NLM RxNav');
    },
  );

  test(
    'openFDA returns label-backed positive text with unknown severity',
    () async {
      final client = MockClient((request) async {
        final search = (request.url.queryParameters['search'] ?? '')
            .toLowerCase();
        if (search.contains('aspirin')) {
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'openfda': {
                    'generic_name': ['aspirin'],
                    'brand_name': ['aspirin'],
                  },
                  'drug_interactions': [
                    'Aspirin may interact with warfarin; consult a pharmacist.',
                  ],
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'results': [
              {
                'openfda': {
                  'generic_name': ['warfarin'],
                  'brand_name': ['coumadin'],
                },
                'drug_interactions': [],
              },
            ],
          }),
          200,
        );
      });
      final provider = InteractionCheckerProvider(
        service: OpenFdaInteractionService(
          client: client,
          baseUri: Uri.parse('https://example.test'),
        ),
      );

      await provider.check(['Aspirin', 'Warfarin']);

      expect(provider.result?.status, InteractionLookupStatus.available);
      expect(provider.result?.findings, hasLength(1));
      expect(
        provider.result?.findings.single.severity,
        InteractionSeverity.unknown,
      );
      expect(provider.result?.sourceName, 'FDA openFDA Drug Labels');
    },
  );

  test('openFDA negative result does not claim no interaction', () async {
    final client = MockClient(
      (request) async => http.Response(
        jsonEncode({
          'results': [
            {
              'openfda': {
                'generic_name': ['vitamin d'],
              },
              'drug_interactions': [],
            },
          ],
        }),
        200,
      ),
    );
    final provider = InteractionCheckerProvider(
      service: OpenFdaInteractionService(
        client: client,
        baseUri: Uri.parse('https://example.test'),
      ),
    );

    await provider.check(['Vitamin D', 'Metformin']);

    expect(provider.result?.status, InteractionLookupStatus.available);
    expect(provider.result?.findings, isEmpty);
    expect(provider.result?.message, contains('not a guarantee'));
  });

  test(
    'openFDA unknown medicine is distinguished from network failure',
    () async {
      final unknownClient = MockClient(
        (request) async => http.Response(
          jsonEncode({
            'error': {'code': 'NOT_FOUND', 'message': 'No results'},
          }),
          404,
        ),
      );
      final unknownProvider = InteractionCheckerProvider(
        service: OpenFdaInteractionService(
          client: unknownClient,
          baseUri: Uri.parse('https://example.test'),
        ),
      );
      await unknownProvider.check(['Unknown Pill', 'Aspirin']);
      expect(
        unknownProvider.result?.status,
        InteractionLookupStatus.unknownMedicine,
      );

      final networkClient = MockClient(
        (request) async => throw http.ClientException('Network unavailable'),
      );
      final networkProvider = InteractionCheckerProvider(
        service: OpenFdaInteractionService(
          client: networkClient,
          baseUri: Uri.parse('https://example.test'),
        ),
      );
      await networkProvider.check(['Aspirin', 'Warfarin']);
      expect(
        networkProvider.result?.status,
        InteractionLookupStatus.networkFailure,
      );
    },
  );

  test('openFDA unsupported response is reported safely', () async {
    final client = MockClient(
      (request) async => http.Response('Forbidden', 403),
    );
    final provider = InteractionCheckerProvider(
      service: OpenFdaInteractionService(
        client: client,
        baseUri: Uri.parse('https://example.test'),
      ),
    );

    await provider.check(['Aspirin', 'Warfarin']);

    expect(provider.result?.status, InteractionLookupStatus.unsupported);
    expect(provider.result?.findings, isEmpty);
  });
}

class _FakeInteractionService implements InteractionCheckService {
  final InteractionCheckResult result;

  const _FakeInteractionService(this.result);

  @override
  Future<InteractionCheckResult> check(List<String> medicineNames) async =>
      result;
}

class _ThrowingInteractionService implements InteractionCheckService {
  @override
  Future<InteractionCheckResult> check(List<String> medicineNames) async {
    throw StateError('Network failure.');
  }
}
