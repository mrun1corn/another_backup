import 'package:flutter/material.dart';

import 'backup_theme.dart';

class AppTheme {
  static ThemeData light() {
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0088CC),
      brightness: Brightness.light,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        color: scheme.surfaceContainerHigh,
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: const OutlineInputBorder(),
        filled: true,
        fillColor: scheme.surface,
      ),
      extensions: const <ThemeExtension<dynamic>>[
        BackupSemanticColors(
          infoBg: Color(0xFFEAF2FF),
          infoFg: Color(0xFF0B3D91),
          successBg: Color(0xFFE9F7EF),
          successFg: Color(0xFF1E7A3B),
          warnBg: Color(0xFFFFF4E5),
          warnFg: Color(0xFF8A4B08),
          errorBg: Color(0xFFFDECEC),
          errorFg: Color(0xFFA32020),
        ),
      ],
    );
  }

  static ThemeData dark() {
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0088CC),
      brightness: Brightness.dark,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        color: scheme.surfaceContainerHigh,
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: const OutlineInputBorder(),
        filled: true,
        fillColor: scheme.surfaceContainer,
      ),
      extensions: const <ThemeExtension<dynamic>>[
        BackupSemanticColors(
          infoBg: Color(0xFF163A66),
          infoFg: Color(0xFFD3E6FF),
          successBg: Color(0xFF184728),
          successFg: Color(0xFFD5F4DF),
          warnBg: Color(0xFF5A4308),
          warnFg: Color(0xFFFFE9BE),
          errorBg: Color(0xFF5F1C1C),
          errorFg: Color(0xFFFFD8D8),
        ),
      ],
    );
  }
}
