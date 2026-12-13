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

    await preferences.saveLastFilter('Low stock');

    expect(await preferences.loadLastFilter(), 'Low stock');
  });

  test('returns defaults when nothing is stored', () async {
    final preferences = PreferencesService();

    expect(await preferences.loadThemeMode(), ThemeMode.system);
    expect(
      await preferences.loadSeedColor(),
      const Color(PreferencesService.defaultSeedColor),
    );
    expect(await preferences.loadLastFilter(), 'All');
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

    expect(await preferences.loadLastFilter(), 'All');
  });

  test('saves and loads the dose reminder setting', () async {
    final preferences = PreferencesService();

    expect(await preferences.loadDoseRemindersEnabled(), isTrue);
    await preferences.saveDoseRemindersEnabled(false);

    expect(await preferences.loadDoseRemindersEnabled(), isFalse);
  });
}
