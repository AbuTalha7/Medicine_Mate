import 'package:flutter/material.dart';

final ValueNotifier<ThemeMode> themeModeNotifier = ValueNotifier<ThemeMode>(
  ThemeMode.light,
);
final ValueNotifier<Color> themeSeedColorNotifier = ValueNotifier<Color>(
  const Color(0xFF1F7A8C),
);
