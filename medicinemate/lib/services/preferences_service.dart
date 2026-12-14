import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PreferencesService {
  // Legacy values are preserved but not imported because their owner is unknown.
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
  static const _accountPreferenceKeys = [
    notificationReadIdsKey,
    refillAlertsEnabledKey,
    appointmentRemindersEnabledKey,
    emergencyContactNumberKey,
    lastFilterKey,
    doseRemindersEnabledKey,
    doseReminderPermissionExplainedKey,
  ];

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
      debugPrint('Could not load theme mode: ${error.runtimeType}');
      return defaultThemeMode;
    }
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    try {
      final preferences = await _getPreferences();
      await preferences.setString(themeModeKey, mode.name);
    } catch (error) {
      debugPrint('Could not save theme mode: ${error.runtimeType}');
    }
  }

  Future<Color> loadSeedColor() async {
    try {
      final preferences = await _getPreferences();
      final value = preferences.getInt(seedColorKey);
      return value == null ? const Color(defaultSeedColor) : Color(value);
    } catch (error) {
      debugPrint('Could not load seed color: ${error.runtimeType}');
      return const Color(defaultSeedColor);
    }
  }

  Future<void> saveSeedColor(Color color) async {
    try {
      final preferences = await _getPreferences();
      await preferences.setInt(seedColorKey, color.toARGB32());
    } catch (error) {
      debugPrint('Could not save seed color: ${error.runtimeType}');
    }
  }

  Future<String> loadLastFilter({required String? userId}) async {
    final key = _accountKey(lastFilterKey, userId);
    if (key == null) return defaultLastFilter;
    try {
      final preferences = await _getPreferences();
      return preferences.getString(key) ?? defaultLastFilter;
    } catch (error) {
      debugPrint(
        'Could not load account filter preference: ${error.runtimeType}',
      );
      return defaultLastFilter;
    }
  }

  Future<void> saveLastFilter(String filter, {required String? userId}) async {
    final key = _requiredAccountKey(lastFilterKey, userId);
    try {
      final preferences = await _getPreferences();
      final saved = await preferences.setString(key, filter);
      if (!saved) throw StateError('Could not save filter preference.');
    } catch (error) {
      debugPrint(
        'Could not save account filter preference: ${error.runtimeType}',
      );
      rethrow;
    }
  }

  Future<bool> loadDoseRemindersEnabled({required String? userId}) =>
      _loadAccountBool(
        doseRemindersEnabledKey,
        userId,
        defaultDoseRemindersEnabled,
      );

  Future<void> saveDoseRemindersEnabled(
    bool enabled, {
    required String? userId,
  }) async {
    await _saveAccountBool(doseRemindersEnabledKey, userId, enabled);
    notificationPreferencesRevision.value++;
  }

  Future<bool> loadDoseReminderPermissionExplained({required String? userId}) =>
      _loadAccountBool(doseReminderPermissionExplainedKey, userId, false);

  Future<void> saveDoseReminderPermissionExplained({
    required String? userId,
  }) async {
    await _saveAccountBool(doseReminderPermissionExplainedKey, userId, true);
  }

  Future<Set<String>> loadReadNotificationIds({required String? userId}) async {
    final key = _accountKey(notificationReadIdsKey, userId);
    if (key == null) return {};
    try {
      final preferences = await _getPreferences();
      return (preferences.getStringList(key) ?? const [])
          .where((id) => id.trim().isNotEmpty)
          .toSet();
    } catch (error) {
      debugPrint(
        'Could not load account notification state: ${error.runtimeType}',
      );
      return {};
    }
  }

  Future<void> saveReadNotificationIds(
    Set<String> ids, {
    required String? userId,
  }) async {
    final key = _requiredAccountKey(notificationReadIdsKey, userId);
    try {
      final preferences = await _getPreferences();
      final saved = await preferences.setStringList(
        key,
        ids.where((id) => id.trim().isNotEmpty).toList()..sort(),
      );
      if (!saved) throw StateError('Could not save notification read status.');
      notificationPreferencesRevision.value++;
    } catch (error) {
      debugPrint(
        'Could not save account notification state: ${error.runtimeType}',
      );
      rethrow;
    }
  }

  Future<bool> loadRefillAlertsEnabled({required String? userId}) =>
      _loadAccountBool(
        refillAlertsEnabledKey,
        userId,
        defaultRefillAlertsEnabled,
      );

  Future<void> saveRefillAlertsEnabled(
    bool enabled, {
    required String? userId,
  }) async {
    await _saveAccountBool(refillAlertsEnabledKey, userId, enabled);
    notificationPreferencesRevision.value++;
  }

  Future<bool> loadAppointmentRemindersEnabled({required String? userId}) =>
      _loadAccountBool(
        appointmentRemindersEnabledKey,
        userId,
        defaultAppointmentRemindersEnabled,
      );

  Future<void> saveAppointmentRemindersEnabled(
    bool enabled, {
    required String? userId,
  }) async {
    await _saveAccountBool(appointmentRemindersEnabledKey, userId, enabled);
    notificationPreferencesRevision.value++;
  }

  Future<String> loadEmergencyNumber() async {
    try {
      final preferences = await _getPreferences();
      return preferences.getString(emergencyNumberKey) ??
          defaultEmergencyNumber;
    } catch (error) {
      debugPrint('Could not load emergency number: ${error.runtimeType}');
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

  Future<String> loadEmergencyContactNumber({required String? userId}) async {
    final key = _accountKey(emergencyContactNumberKey, userId);
    if (key == null) return '';
    try {
      final preferences = await _getPreferences();
      return preferences.getString(key) ?? '';
    } catch (error) {
      debugPrint(
        'Could not load account emergency contact: ${error.runtimeType}',
      );
      return '';
    }
  }

  Future<void> saveEmergencyContactNumber(
    String number, {
    required String? userId,
  }) async {
    final key = _requiredAccountKey(emergencyContactNumberKey, userId);
    final preferences = await _getPreferences();
    final normalized = number.trim();
    final saved = normalized.isEmpty
        ? !preferences.containsKey(key) || await preferences.remove(key)
        : await preferences.setString(key, normalized);
    if (!saved) throw StateError('Could not save emergency contact number.');
  }

  Future<void> clearAccountPreferences(String userId) async {
    final preferences = await _getPreferences();
    for (final baseKey in _accountPreferenceKeys) {
      final key = _requiredAccountKey(baseKey, userId);
      if (preferences.containsKey(key) && !await preferences.remove(key)) {
        throw StateError('Could not clear account preferences.');
      }
    }
    notificationPreferencesRevision.value++;
  }

  Future<bool> _loadAccountBool(
    String baseKey,
    String? userId,
    bool defaultValue,
  ) async {
    final key = _accountKey(baseKey, userId);
    if (key == null) return defaultValue;
    try {
      return (await _getPreferences()).getBool(key) ?? defaultValue;
    } catch (error) {
      debugPrint(
        'Could not load account notification preference: ${error.runtimeType}',
      );
      return defaultValue;
    }
  }

  Future<void> _saveAccountBool(
    String baseKey,
    String? userId,
    bool value,
  ) async {
    final key = _requiredAccountKey(baseKey, userId);
    try {
      final saved = await (await _getPreferences()).setBool(key, value);
      if (!saved) throw StateError('Could not save account preference.');
    } catch (error) {
      debugPrint('Could not save account preference: ${error.runtimeType}');
      rethrow;
    }
  }

  String? _accountKey(String baseKey, String? userId) {
    final normalizedId = userId?.trim();
    if (normalizedId == null || normalizedId.isEmpty) return null;
    return '$baseKey.${Uri.encodeComponent(normalizedId)}';
  }

  String _requiredAccountKey(String baseKey, String? userId) {
    final key = _accountKey(baseKey, userId);
    if (key == null) {
      throw StateError('Sign in before saving account preferences.');
    }
    return key;
  }
}
