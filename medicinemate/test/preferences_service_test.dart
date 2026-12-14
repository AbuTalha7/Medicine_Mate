import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/services/preferences_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('saves and loads theme mode', () async {
    final preferences = PreferencesService();

    await preferences.saveThemeMode(ThemeMode.dark);

    expect(await preferences.loadThemeMode(), ThemeMode.dark);
  });

  test('saves and loads seed color', () async {
    final preferences = PreferencesService();

    await preferences.saveSeedColor(Colors.purple);

    expect(await preferences.loadSeedColor(), const Color(0xFF9C27B0));
  });

  test('saves and loads last filter', () async {
    final preferences = PreferencesService();

    await preferences.saveLastFilter('Low stock', userId: 'user-a');

    expect(await preferences.loadLastFilter(userId: 'user-a'), 'Low stock');
  });

  test('returns defaults when nothing is stored', () async {
    final preferences = PreferencesService();

    expect(await preferences.loadThemeMode(), ThemeMode.system);
    expect(
      await preferences.loadSeedColor(),
      const Color(PreferencesService.defaultSeedColor),
    );
    expect(await preferences.loadLastFilter(userId: 'user-a'), 'All');
  });

  test('invalid stored theme mode falls back to system', () async {
    SharedPreferences.setMockInitialValues({
      PreferencesService.themeModeKey: 'invalid',
    });
    final preferences = PreferencesService();

    expect(await preferences.loadThemeMode(), ThemeMode.system);
  });

  test('invalid stored seed color falls back to default', () async {
    SharedPreferences.setMockInitialValues({
      PreferencesService.seedColorKey: 'not-an-int',
    });
    final preferences = PreferencesService();

    expect(
      await preferences.loadSeedColor(),
      const Color(PreferencesService.defaultSeedColor),
    );
  });

  test('invalid stored filter falls back to All', () async {
    SharedPreferences.setMockInitialValues({
      PreferencesService.lastFilterKey: 42,
    });
    final preferences = PreferencesService();

    expect(await preferences.loadLastFilter(userId: 'user-a'), 'All');
  });

  test('saves and loads the dose reminder setting', () async {
    final preferences = PreferencesService();

    expect(
      await preferences.loadDoseRemindersEnabled(userId: 'user-a'),
      isTrue,
    );
    await preferences.saveDoseRemindersEnabled(false, userId: 'user-a');

    expect(
      await preferences.loadDoseRemindersEnabled(userId: 'user-a'),
      isFalse,
    );
  });

  test(
    'account preferences remain isolated and restore after switching',
    () async {
      final preferences = PreferencesService();

      await preferences.saveDoseRemindersEnabled(false, userId: 'user-a');
      await preferences.saveAppointmentRemindersEnabled(true, userId: 'user-a');
      await preferences.saveRefillAlertsEnabled(false, userId: 'user-a');
      await preferences.saveLastFilter('Low stock', userId: 'user-a');
      await preferences.saveReadNotificationIds({
        'medicine:private-a',
      }, userId: 'user-a');
      await preferences.saveEmergencyContactNumber(
        '+15550000001',
        userId: 'user-a',
      );

      expect(
        await preferences.loadDoseRemindersEnabled(userId: 'user-b'),
        isTrue,
      );
      expect(
        await preferences.loadAppointmentRemindersEnabled(userId: 'user-b'),
        isFalse,
      );
      expect(
        await preferences.loadRefillAlertsEnabled(userId: 'user-b'),
        isTrue,
      );
      expect(await preferences.loadLastFilter(userId: 'user-b'), 'All');
      expect(
        await preferences.loadReadNotificationIds(userId: 'user-b'),
        isEmpty,
      );
      expect(
        await preferences.loadEmergencyContactNumber(userId: 'user-b'),
        isEmpty,
      );

      await preferences.saveAppointmentRemindersEnabled(true, userId: 'user-b');
      final returningAccount = PreferencesService();
      expect(
        await returningAccount.loadAppointmentRemindersEnabled(
          userId: 'user-a',
        ),
        isTrue,
      );
      expect(
        await returningAccount.loadDoseRemindersEnabled(userId: 'user-a'),
        isFalse,
      );
      expect(
        await returningAccount.loadLastFilter(userId: 'user-a'),
        'Low stock',
      );
      expect(await returningAccount.loadReadNotificationIds(userId: 'user-a'), {
        'medicine:private-a',
      });
      expect(
        await returningAccount.loadEmergencyContactNumber(userId: 'user-a'),
        '+15550000001',
      );
    },
  );

  test(
    'does not assign ambiguous legacy values to the first signed-in user',
    () async {
      SharedPreferences.setMockInitialValues({
        PreferencesService.doseRemindersEnabledKey: false,
        PreferencesService.appointmentRemindersEnabledKey: true,
        PreferencesService.emergencyContactNumberKey: '+15559999999',
        PreferencesService.notificationReadIdsKey: ['private:legacy-id'],
      });
      final preferences = PreferencesService();

      expect(
        await preferences.loadDoseRemindersEnabled(userId: 'user-a'),
        isTrue,
      );
      expect(
        await preferences.loadAppointmentRemindersEnabled(userId: 'user-a'),
        isFalse,
      );
      expect(
        await preferences.loadReadNotificationIds(userId: 'user-a'),
        isEmpty,
      );
      expect(
        await preferences.loadEmergencyContactNumber(userId: 'user-a'),
        isEmpty,
      );
      final stored = await SharedPreferences.getInstance();
      expect(
        stored.getBool(PreferencesService.doseRemindersEnabledKey),
        isFalse,
      );
      expect(
        stored.getString(PreferencesService.emergencyContactNumberKey),
        '+15559999999',
      );
    },
  );

  test('malformed account preference values fall back safely', () async {
    SharedPreferences.setMockInitialValues({
      '${PreferencesService.doseRemindersEnabledKey}.user-a': 'invalid',
      '${PreferencesService.lastFilterKey}.user-a': 42,
      '${PreferencesService.notificationReadIdsKey}.user-a': 'invalid',
      '${PreferencesService.emergencyContactNumberKey}.user-a': 42,
    });
    final preferences = PreferencesService();

    expect(
      await preferences.loadDoseRemindersEnabled(userId: 'user-a'),
      isTrue,
    );
    expect(await preferences.loadLastFilter(userId: 'user-a'), 'All');
    expect(
      await preferences.loadReadNotificationIds(userId: 'user-a'),
      isEmpty,
    );
    expect(
      await preferences.loadEmergencyContactNumber(userId: 'user-a'),
      isEmpty,
    );
  });

  test(
    'account deletion clears only that account and keeps global settings',
    () async {
      final preferences = PreferencesService();
      await preferences.saveEmergencyNumber('911');
      await preferences.saveEmergencyContactNumber(
        '+15550000001',
        userId: 'user-a',
      );
      await preferences.saveEmergencyContactNumber(
        '+15550000002',
        userId: 'user-b',
      );
      await preferences.saveAppointmentRemindersEnabled(true, userId: 'user-a');
      await preferences.saveAppointmentRemindersEnabled(
        false,
        userId: 'user-b',
      );
      await preferences.saveDoseRemindersEnabled(false, userId: 'user-a');
      await preferences.saveDoseRemindersEnabled(true, userId: 'user-b');
      await preferences.saveRefillAlertsEnabled(false, userId: 'user-a');
      await preferences.saveReadNotificationIds({
        'private:a',
      }, userId: 'user-a');
      await preferences.saveReadNotificationIds({
        'private:b',
      }, userId: 'user-b');
      await preferences.saveLastFilter('Low stock', userId: 'user-a');
      await preferences.saveDoseReminderPermissionExplained(userId: 'user-a');
      await preferences.saveThemeMode(ThemeMode.dark);

      await preferences.clearAccountPreferences('user-a');

      expect(
        await preferences.loadEmergencyContactNumber(userId: 'user-a'),
        isEmpty,
      );
      expect(
        await preferences.loadAppointmentRemindersEnabled(userId: 'user-a'),
        isFalse,
      );
      expect(
        await preferences.loadDoseRemindersEnabled(userId: 'user-a'),
        isTrue,
      );
      expect(
        await preferences.loadRefillAlertsEnabled(userId: 'user-a'),
        isTrue,
      );
      expect(
        await preferences.loadReadNotificationIds(userId: 'user-a'),
        isEmpty,
      );
      expect(await preferences.loadLastFilter(userId: 'user-a'), 'All');
      expect(
        await preferences.loadDoseReminderPermissionExplained(userId: 'user-a'),
        isFalse,
      );
      expect(
        await preferences.loadEmergencyContactNumber(userId: 'user-b'),
        '+15550000002',
      );
      expect(
        await preferences.loadAppointmentRemindersEnabled(userId: 'user-b'),
        isFalse,
      );
      expect(
        await preferences.loadDoseRemindersEnabled(userId: 'user-b'),
        isTrue,
      );
      expect(await preferences.loadReadNotificationIds(userId: 'user-b'), {
        'private:b',
      });
      expect(await preferences.loadEmergencyNumber(), '911');
      expect(await preferences.loadThemeMode(), ThemeMode.dark);
    },
  );

  test('account-specific writes require an authenticated UID', () async {
    final preferences = PreferencesService();

    await expectLater(
      preferences.saveEmergencyContactNumber('123', userId: null),
      throwsStateError,
    );
    await expectLater(
      preferences.saveAppointmentRemindersEnabled(true, userId: '  '),
      throwsStateError,
    );
  });
}
