import 'package:flutter_test/flutter_test.dart';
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
