import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/repositories/in_memory_repository.dart';

void main() {
  test('account deletion clears all in-memory user-owned records', () async {
    final repository = InMemoryRepository();

    await repository.deleteAccountData();

    expect(await repository.getMedicines(), isEmpty);
    expect(await repository.getDoseLogs(), isEmpty);
    expect(await repository.getAppointments(), isEmpty);
    expect(await repository.getRefillRecords(), isEmpty);
    expect(await repository.getPrescriptions(), isEmpty);
    expect(await repository.getPrescriptionImage('any-id'), isNull);
  });
}
