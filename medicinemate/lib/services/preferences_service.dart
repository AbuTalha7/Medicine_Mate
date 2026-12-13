import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PreferencesService {
  static const notificationReadIdsKey = 'notifications.in_app_read_ids';
  static const refillAlertsEnabledKey = 'notifications.refill_alerts_enabled';
  static const appointmentRemindersEnabledKey =
      'notifications.appointment_reminders_enabled';
  static const emergencyNumberKey = 'emergency.number';
  static const emergencyContactNumberKey = 'emergency.contact_number';

  static final ValueNotifier<int> notificationPreferencesRevision =
      ValueNotifier(0);

  static const themeModeKey = 'appearance.theme_mode';
  static const seedColorKey = 'appearance.seed_color';
  static const lastFilterKey = 'medicine.last_filter';
  static const doseRemindersEnabledKey = 'notifications.dose_reminders_enabled';
  static const doseReminderPermissionExplainedKey =
      'notifications.dose_permission_explained';

  static const defaultThemeMode = ThemeMode.system;
  static const defaultSeedColor = 0xFF1F7A8C;
  static const defaultLastFilter = 'All';
  static const defaultDoseRemindersEnabled = true;
  static const defaultRefillAlertsEnabled = true;
  static const defaultAppointmentRemindersEnabled = false;
  static const defaultEmergencyNumber = '1122';

  SharedPreferences? _preferences;

  Future<SharedPreferences> _getPreferences() async =>
      _preferences ??= await SharedPreferences.getInstance();

  Future<ThemeMode> loadThemeMode() async {
    try {
      final preferences = await _getPreferences();
      return switch (preferences.getString(themeModeKey)) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => defaultThemeMode,
      };
    } catch (error) {
      debugPrint('Could not load theme mode: $error');
      return defaultThemeMode;
    }
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    try {
      final preferences = await _getPreferences();
      await preferences.setString(themeModeKey, mode.name);
    } catch (error) {
      debugPrint('Could not save theme mode: $error');
    }
  }

  Future<Color> loadSeedColor() async {
    try {
      final preferences = await _getPreferences();
      final value = preferences.getInt(seedColorKey);
      return value == null ? const Color(defaultSeedColor) : Color(value);
    } catch (error) {
      debugPrint('Could not load seed color: $error');
      return const Color(defaultSeedColor);
    }
  }

  Future<void> saveSeedColor(Color color) async {
    try {
      final preferences = await _getPreferences();
      await preferences.setInt(seedColorKey, color.toARGB32());
    } catch (error) {
      debugPrint('Could not save seed color: $error');
    }
  }

  Future<String> loadLastFilter() async {
    try {
      final preferences = await _getPreferences();
      return preferences.getString(lastFilterKey) ?? defaultLastFilter;
    } catch (error) {
      debugPrint('Could not load last filter: $error');
      return defaultLastFilter;
    }
  }

  Future<void> saveLastFilter(String filter) async {
    try {
      final preferences = await _getPreferences();
      await preferences.setString(lastFilterKey, filter);
    } catch (error) {
      debugPrint('Could not save last filter: $error');
    }
  }

  Future<bool> loadDoseRemindersEnabled() async {
    try {
      final preferences = await _getPreferences();
      return preferences.getBool(doseRemindersEnabledKey) ??
          defaultDoseRemindersEnabled;
    } catch (error) {
      debugPrint('Could not load dose reminder setting: $error');
      return defaultDoseRemindersEnabled;
    }
  }

  Future<void> saveDoseRemindersEnabled(bool enabled) async {
    try {
      final preferences = await _getPreferences();
      await preferences.setBool(doseRemindersEnabledKey, enabled);
    } catch (error) {
      debugPrint('Could not save dose reminder setting: $error');
    }
  }

  Future<bool> loadDoseReminderPermissionExplained() async {
    try {
      final preferences = await _getPreferences();
      return preferences.getBool(doseReminderPermissionExplainedKey) ?? false;
    } catch (error) {
      debugPrint('Could not load reminder permission prompt state: $error');
      return false;
    }
  }

  Future<void> saveDoseReminderPermissionExplained() async {
    try {
      final preferences = await _getPreferences();
      await preferences.setBool(doseReminderPermissionExplainedKey, true);
    } catch (error) {
      debugPrint('Could not save reminder permission prompt state: $error');
    }
  }

  Future<Set<String>> loadReadNotificationIds() async {
    final preferences = await _getPreferences();
    return (preferences.getStringList(notificationReadIdsKey) ?? const [])
        .toSet();
  }

  Future<void> saveReadNotificationIds(Set<String> ids) async {
    final preferences = await _getPreferences();
    final saved = await preferences.setStringList(
      notificationReadIdsKey,
      ids.toList()..sort(),
    );
    if (!saved) throw StateError('Could not save notification read status.');
    notificationPreferencesRevision.value++;
  }

  Future<bool> loadRefillAlertsEnabled() async {
    try {
      final preferences = await _getPreferences();
      return preferences.getBool(refillAlertsEnabledKey) ??
          defaultRefillAlertsEnabled;
    } catch (error) {
      debugPrint('Could not load refill alert setting: $error');
      return defaultRefillAlertsEnabled;
    }
  }

  Future<void> saveRefillAlertsEnabled(bool enabled) async {
    try {
      final preferences = await _getPreferences();
      await preferences.setBool(refillAlertsEnabledKey, enabled);
      notificationPreferencesRevision.value++;
    } catch (error) {
      debugPrint('Could not save refill alert setting: $error');
      rethrow;
    }
  }

  Future<bool> loadAppointmentRemindersEnabled() async {
    try {
      final preferences = await _getPreferences();
      return preferences.getBool(appointmentRemindersEnabledKey) ??
          defaultAppointmentRemindersEnabled;
    } catch (error) {
      debugPrint('Could not load appointment reminder setting: $error');
      return defaultAppointmentRemindersEnabled;
    }
  }

  Future<void> saveAppointmentRemindersEnabled(bool enabled) async {
    try {
      final preferences = await _getPreferences();
      await preferences.setBool(appointmentRemindersEnabledKey, enabled);
      notificationPreferencesRevision.value++;
    } catch (error) {
      debugPrint('Could not save appointment reminder setting: $error');
      rethrow;
    }
  }

  Future<String> loadEmergencyNumber() async {
    try {
      final preferences = await _getPreferences();
      return preferences.getString(emergencyNumberKey) ??
          defaultEmergencyNumber;
    } catch (error) {
      debugPrint('Could not load emergency number: $error');
      return defaultEmergencyNumber;
    }
  }

  Future<void> saveEmergencyNumber(String number) async {
    final preferences = await _getPreferences();
    final saved = await preferences.setString(
      emergencyNumberKey,
      number.trim(),
    );
    if (!saved) throw StateError('Could not save emergency number.');
  }

  Future<String> loadEmergencyContactNumber() async {
    try {
      final preferences = await _getPreferences();
      return preferences.getString(emergencyContactNumberKey) ?? '';
    } catch (error) {
      debugPrint('Could not load emergency contact number: $error');
      return '';
    }
  }

  Future<void> saveEmergencyContactNumber(String number) async {
    final preferences = await _getPreferences();
    final normalized = number.trim();
    final saved = normalized.isEmpty
        ? await preferences.remove(emergencyContactNumberKey)
        : await preferences.setString(emergencyContactNumberKey, normalized);
    if (!saved) throw StateError('Could not save emergency contact number.');
  }
}
