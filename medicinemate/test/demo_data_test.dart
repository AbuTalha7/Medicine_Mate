import 'package:flutter_test/flutter_test.dart';

import 'package:medicinemate/repositories/in_memory_repository.dart';
import 'package:medicinemate/utils/demo_data.dart';
import 'package:medicinemate/utils/dose_stats.dart';

void main() {
  final now = DateTime(2026, 12, 13, 14);

  test('generates the requested medicines and a five-day streak', () {
    final bundle = generateDemoData(photoBase64: 'ZGVtby1waG90bw==', now: now);

    expect(bundle.medicines, hasLength(6));
    expect(bundle.doseLogs, hasLength(140));
    expect(bundle.appointments, hasLength(2));
    expect(bundle.refills, hasLength(3));
    expect(bundle.medicines.map((item) => item.frequency).toSet(), {
      'Once daily',
      'Twice daily',
      'Three times daily',
      'Custom',
    });
    expect(bundle.medicines.where((item) => item.isCritical), hasLength(1));
    expect(
      bundle.medicines.where(
        (item) => item.remainingStock <= item.lowStockThreshold,
      ),
      hasLength(1),
    );
    expect(
      bundle.doseLogs.where((log) => log.status.name == 'missed'),
      isNotEmpty,
    );
    expect(
      bundle.doseLogs.where((log) => log.status.name == 'skipped'),
      isNotEmpty,
    );
    expect(currentStreak(bundle.doseLogs, now: now), 5);
    expect(
      bundle.medicines.every(
        (medicine) => medicine.photoBase64 == 'ZGVtby1waG90bw==',
      ),
      isTrue,
    );
  });

  test(
    'in-memory repository upserts stable demo IDs on repeated loads',
    () async {
      final repository = InMemoryRepository();
      await repository.clearAllUserData();
      final bundle = generateDemoData(
        photoBase64: 'ZGVtby1waG90bw==',
        now: now,
      );

      Future<void> saveBundle() => repository.saveDemoData(
        medicines: bundle.medicines,
        doseLogs: bundle.doseLogs,
        appointments: bundle.appointments,
        refills: bundle.refills,
      );

      await saveBundle();
      final firstMedicineIds = (await repository.getMedicines())
          .map((item) => item.id)
          .toSet();
      final firstDoseIds = (await repository.getDoseLogs())
          .map((item) => item.id)
          .toSet();
      await saveBundle();

      expect(await repository.getMedicines(), hasLength(6));
      expect(await repository.getDoseLogs(), hasLength(140));
      expect(await repository.getAppointments(), hasLength(2));
      expect(await repository.getRefillRecords(), hasLength(3));
      expect(
        (await repository.getMedicines()).map((item) => item.id).toSet(),
        firstMedicineIds,
      );
      expect(
        (await repository.getDoseLogs()).map((item) => item.id).toSet(),
        firstDoseIds,
      );
    },
  );
}
