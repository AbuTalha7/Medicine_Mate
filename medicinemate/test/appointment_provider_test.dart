import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/models/appointment.dart';
import 'package:medicinemate/providers/appointment_provider.dart';
import 'package:medicinemate/repositories/in_memory_repository.dart';
import 'package:medicinemate/services/notification_service.dart';
import 'package:medicinemate/services/preferences_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'appointment reminder preference defaults off and persists changes',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = PreferencesService();

      expect(
        await preferences.loadAppointmentRemindersEnabled(userId: 'user-a'),
        isFalse,
      );
      await preferences.saveAppointmentRemindersEnabled(true, userId: 'user-a');
      expect(
        await preferences.loadAppointmentRemindersEnabled(userId: 'user-a'),
        isTrue,
      );
    },
  );

  test('in-memory appointment repository supports validated CRUD', () async {
    final repository = InMemoryRepository();
    final appointment = _futureAppointment('in-memory-lifecycle');

    await repository.addAppointment(appointment);
    await expectLater(repository.addAppointment(appointment), throwsStateError);
    final edited = appointment.copyWith(reason: 'Follow-up');
    await repository.updateAppointment(edited);
    expect(
      (await repository.getAppointments()).singleWhere(
        (item) => item.id == appointment.id,
      ),
      edited,
    );
    await repository.deleteAppointment(appointment.id);
    expect(
      (await repository.getAppointments()).any(
        (item) => item.id == appointment.id,
      ),
      isFalse,
    );
    await expectLater(
      repository.deleteAppointment(appointment.id),
      throwsStateError,
    );
  });

  late _UserScopedAppointmentRepository repository;
  late _FakeAppointmentReminderCoordinator reminders;
  late AppointmentProvider provider;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    repository = _UserScopedAppointmentRepository()..activeUserId = 'user-a';
    reminders = _FakeAppointmentReminderCoordinator()..activeUserId = 'user-a';
    final preferences = PreferencesService();
    await preferences.saveAppointmentRemindersEnabled(true, userId: 'user-a');
    provider = AppointmentProvider(
      repository,
      reminders: reminders,
      preferences: preferences,
    );
    provider.reloadForUser('user-a');
    await provider.load();
    reminders.reconciliations.clear();
  });

  tearDown(() {
    provider.dispose();
  });

  test(
    'create, edit, and delete preserve one existing appointment record',
    () async {
      final appointment = _futureAppointment('appointment-1');
      expect(
        await provider.add(appointment),
        AppointmentReminderSyncResult.synchronized,
      );
      await expectLater(provider.add(appointment), throwsStateError);
      expect(provider.appointments, [appointment]);
      expect(await repository.getAppointments(), [appointment]);

      final edited = appointment.copyWith(
        dateTime: appointment.dateTime.add(const Duration(hours: 2)),
        remind2Hours: false,
      );
      expect(
        await provider.update(edited),
        AppointmentReminderSyncResult.synchronized,
      );
      expect(provider.appointments, [edited]);
      expect(await repository.getAppointments(), [edited]);
      expect(reminders.reconciliations.last.appointments, [edited]);

      expect(
        await provider.delete(appointment.id),
        AppointmentReminderSyncResult.synchronized,
      );
      expect(provider.appointments, isEmpty);
      expect(await repository.getAppointments(), isEmpty);
      expect(reminders.reconciliations.last.removedAppointments, [edited]);
    },
  );

  test('rejects missing required fields, past creation, and rescheduling to the past', () async {
    final now = DateTime.now();
    await expectLater(
      provider.add(_futureAppointment('blank', doctorName: '  ')),
      throwsArgumentError,
    );
    await expectLater(
      provider.add(
        _futureAppointment(
          'past',
          dateTime: now.subtract(const Duration(days: 1)),
        ),
      ),
      throwsArgumentError,
    );

    final appointment = _futureAppointment('future');
    await provider.add(appointment);
    await expectLater(
      provider.update(
        appointment.copyWith(
          dateTime: now.subtract(const Duration(minutes: 1)),
        ),
      ),
      throwsArgumentError,
    );
    expect(provider.appointments, [appointment]);
  });

  test('permission denial and scheduling failures preserve persisted appointment data', () async {
    final appointment = _futureAppointment('saved-before-reminder');
    reminders.result = AppointmentReminderSyncResult.permissionDenied;

    expect(
      await provider.add(appointment),
      AppointmentReminderSyncResult.permissionDenied,
    );
    expect(await repository.getAppointments(), [appointment]);
    expect(provider.reminderError, contains('permission'));

    reminders.result = AppointmentReminderSyncResult.failed;
    expect(
      await provider.update(appointment.copyWith(reason: 'Updated reason')),
      AppointmentReminderSyncResult.failed,
    );
    expect(provider.appointments.single.reason, 'Updated reason');
    expect(await repository.getAppointments(), hasLength(1));
    expect(provider.reminderError, contains('could not be updated'));

    reminders.result = AppointmentReminderSyncResult.synchronized;
    await provider.retryReminderSync();
    expect(provider.reminderError, isNull);
  });

  test('global reminder setting is passed through without scheduling when disabled', () async {
    await PreferencesService().saveAppointmentRemindersEnabled(
      false,
      userId: 'user-a',
    );

    final result = await provider.add(_futureAppointment('reminders-off'));

    expect(result, AppointmentReminderSyncResult.disabled);
    expect(reminders.reconciliations.last.enabled, isFalse);
    expect(await repository.getAppointments(), hasLength(1));
  });

  test(
    'account mismatch blocks mutations and switching clears old account views',
    () async {
      final first = _futureAppointment('user-a-appointment');
      await provider.add(first);
      reminders.activeUserId = 'user-b';

      await expectLater(
        provider.add(_futureAppointment('blocked')),
        throwsStateError,
      );
      expect(await repository.getAppointments(), [first]);

      repository.activeUserId = 'user-b';
      provider.reloadForUser('user-b');
      await provider.load();
      expect(provider.appointments, isEmpty);
      await Future<void>.delayed(Duration.zero);
      expect(
        reminders.cancelledAppointments,
        contains((appointment: first, userId: 'user-a')),
      );
      expect(
        reminders.cancellationScopes,
        contains((userId: 'user-a', includeLegacy: false)),
      );
    },
  );

  test(
    'startup load reconciles persisted appointments for the active UID',
    () async {
      final appointment = _futureAppointment('restart');
      await repository.addAppointment(appointment);

      await provider.load();

      expect(provider.appointments, [appointment]);
      expect(reminders.reconciliations.last.userId, 'user-a');
      expect(reminders.reconciliations.last.appointments, [appointment]);
    },
  );
}

Appointment _futureAppointment(
  String id, {
  DateTime? dateTime,
  String doctorName = 'Dr. Example',
}) {
  return Appointment(
    id: id,
    doctorName: doctorName,
    reason: 'Consultation',
    dateTime: dateTime ?? DateTime.now().add(const Duration(days: 3)),
    location: 'Clinic',
    notes: '',
  );
}

class _UserScopedAppointmentRepository extends InMemoryRepository {
  String activeUserId = '';
  final Map<String, List<Appointment>> _appointmentsByUser = {};

  List<Appointment> get _currentAppointments =>
      _appointmentsByUser.putIfAbsent(activeUserId, () => []);

  @override
  Future<List<Appointment>> getAppointments() async =>
      List.unmodifiable(_currentAppointments);

  @override
  Future<void> addAppointment(Appointment appointment) async {
    appointment.validateForSave(now: DateTime.now());
    if (_currentAppointments.any((item) => item.id == appointment.id)) {
      throw StateError('An appointment with this ID already exists.');
    }
    _currentAppointments.add(appointment);
  }

  @override
  Future<void> updateAppointment(Appointment appointment) async {
    final index = _currentAppointments.indexWhere(
      (item) => item.id == appointment.id,
    );
    if (index < 0) throw StateError('The appointment no longer exists.');
    appointment.validateForSave(
      now: DateTime.now(),
      existing: _currentAppointments[index],
    );
    _currentAppointments[index] = appointment;
  }

  @override
  Future<void> deleteAppointment(String appointmentId) async {
    final exists = _currentAppointments.any((item) => item.id == appointmentId);
    if (!exists) throw StateError('The appointment no longer exists.');
    _currentAppointments.removeWhere((item) => item.id == appointmentId);
  }
}

class _FakeAppointmentReminderCoordinator
    implements AppointmentReminderCoordinator {
  String? activeUserId;
  AppointmentReminderSyncResult result =
      AppointmentReminderSyncResult.synchronized;
  final List<
    ({
      List<Appointment> appointments,
      List<Appointment> removedAppointments,
      bool enabled,
      String userId,
    })
  >
  reconciliations = [];
  final List<({Appointment appointment, String userId})> cancelledAppointments =
      [];
  final List<({String userId, bool includeLegacy})> cancellationScopes = [];

  @override
  bool isAuthenticatedFor(String userId) => activeUserId == userId;

  @override
  Future<AppointmentReminderSyncResult> reconcileAppointmentReminders({
    required List<Appointment> appointments,
    required List<Appointment> removedAppointments,
    required bool enabled,
    required String userId,
  }) async {
    reconciliations.add((
      appointments: appointments,
      removedAppointments: removedAppointments,
      enabled: enabled,
      userId: userId,
    ));
    if (!isAuthenticatedFor(userId)) {
      return AppointmentReminderSyncResult.accountChanged;
    }
    if (!enabled) return AppointmentReminderSyncResult.disabled;
    return result;
  }

  @override
  Future<void> cancelAppointmentRemindersForUser(
    Appointment appointment, {
    required String userId,
    bool includeLegacy = false,
  }) async {
    cancelledAppointments.add((appointment: appointment, userId: userId));
    cancellationScopes.add((userId: userId, includeLegacy: includeLegacy));
  }
}
