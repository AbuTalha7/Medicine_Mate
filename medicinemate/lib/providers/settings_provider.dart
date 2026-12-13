import 'package:flutter/material.dart';

import '../theme/theme_controller.dart';

class SettingsProvider extends ChangeNotifier {
  ThemeMode get themeMode => themeModeNotifier.value;
  Color get seedColor => themeSeedColorNotifier.value;

  SettingsProvider() {
    themeModeNotifier.addListener(_notify);
    themeSeedColorNotifier.addListener(_notify);
  }

  void setThemeMode(ThemeMode mode) {
    themeModeNotifier.value = mode;
  }

  void setSeedColor(Color color) {
    themeSeedColorNotifier.value = color;
  }

  void _notify() => notifyListeners();

  @override
  void dispose() {
    themeModeNotifier.removeListener(_notify);
    themeSeedColorNotifier.removeListener(_notify);
    super.dispose();
  }
}
