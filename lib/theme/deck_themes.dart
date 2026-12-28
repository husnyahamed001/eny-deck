import 'package:flutter/material.dart';

enum DeckThemeId {
  macosDarkGlass('macos_dark', 'macOS Dark Glass'),
  macosLightFrosted('macos_light', 'macOS Light Frosted'),
  midnightOled('midnight_oled', 'Midnight OLED'),
  slate('slate', 'Slate');

  final String key;
  final String label;
  const DeckThemeId(this.key, this.label);

  static DeckThemeId fromKey(String? k) {
    return DeckThemeId.values.firstWhere(
      (e) => e.key == k,
      orElse: () => DeckThemeId.macosDarkGlass,
    );
  }
}

class DeckPalette {
  final DeckThemeId id;
  final Brightness brightness;
  final List<Color> bgGradient;
  final Color windowBg;
  final Color cardBg;
  final Color subtleBg;
  final Color border;
  final Color textPrimary;
  final Color textMuted;
  final Color accent;
  final Color accentSoft;
  final Color good;
  final Color warn;
  final Color danger;

  Color get surfaceGlass => cardBg;
  Color get surfaceSolid => windowBg.withAlpha(250);

  const DeckPalette({
    required this.id,
    required this.brightness,
    required this.bgGradient,
    required this.windowBg,
    required this.cardBg,
    required this.subtleBg,
    required this.border,
    required this.textPrimary,
    required this.textMuted,
    required this.accent,
    required this.accentSoft,
    required this.good,
    required this.warn,
    required this.danger,
  });

  static DeckPalette of(DeckThemeId id) {
    switch (id) {
      case DeckThemeId.macosLightFrosted:
        return const DeckPalette(
          id: DeckThemeId.macosLightFrosted,
          brightness: Brightness.light,
          bgGradient: [Color(0xFFE6EEF9), Color(0xFFDCE6F4), Color(0xFFEFF4FB)],
          windowBg: Color(0xCCFFFFFF),
          cardBg: Color(0xB8FFFFFF),
          subtleBg: Color(0x140F172A),
          border: Color(0x220F172A),
          textPrimary: Color(0xFF0F172A),
          textMuted: Color(0xFF52607A),
          accent: Color(0xFF007AFF),
          accentSoft: Color(0x22007AFF),
          good: Color(0xFF28CD41),
          warn: Color(0xFFFF9F0A),
          danger: Color(0xFFFF3B30),
        );
      case DeckThemeId.midnightOled:
        return const DeckPalette(
          id: DeckThemeId.midnightOled,
          brightness: Brightness.dark,
          bgGradient: [Color(0xFF000000), Color(0xFF04070F), Color(0xFF000000)],
          windowBg: Color(0xF005070C),
          cardBg: Color(0xD90B101B),
          subtleBg: Color(0x14FFFFFF),
          border: Color(0x2438BDF8),
          textPrimary: Color(0xFFF8FAFC),
          textMuted: Color(0xFF8EA0BE),
          accent: Color(0xFF38BDF8),
          accentSoft: Color(0x2638BDF8),
          good: Color(0xFF30D158),
          warn: Color(0xFFFF9F0A),
          danger: Color(0xFFFF453A),
        );
      case DeckThemeId.slate:
        return const DeckPalette(
          id: DeckThemeId.slate,
          brightness: Brightness.dark,
          bgGradient: [Color(0xFF131924), Color(0xFF1B2433), Color(0xFF101621)],
          windowBg: Color(0xE61A2230),
          cardBg: Color(0xCC222C3D),
          subtleBg: Color(0x16FFFFFF),
          border: Color(0x26CBD5E1),
          textPrimary: Color(0xFFF1F5F9),
          textMuted: Color(0xFF94A3B8),
          accent: Color(0xFF60A5FA),
          accentSoft: Color(0x2660A5FA),
          good: Color(0xFF34D399),
          warn: Color(0xFFFBBF24),
          danger: Color(0xFFF87171),
        );
      case DeckThemeId.macosDarkGlass:
        return const DeckPalette(
          id: DeckThemeId.macosDarkGlass,
          brightness: Brightness.dark,
          bgGradient: [Color(0xFF0A101E), Color(0xFF0F1B2E), Color(0xFF080D18)],
          windowBg: Color(0xD6101726),
          cardBg: Color(0xB8182236),
          subtleBg: Color(0x14FFFFFF),
          border: Color(0x22FFFFFF),
          textPrimary: Color(0xFFF8FAFC),
          textMuted: Color(0xFF94A3B8),
          accent: Color(0xFF38BDF8),
          accentSoft: Color(0x2438BDF8),
          good: Color(0xFF30D158),
          warn: Color(0xFFFF9F0A),
          danger: Color(0xFFFF5F56),
        );
    }
  }

  ThemeData toThemeData() {
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: bgGradient.first,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: brightness,
        primary: accent,
        surface: cardBg,
      ),
      fontFamily: 'SF Pro Display',
      textTheme: TextTheme(
        titleLarge: TextStyle(color: textPrimary, fontWeight: FontWeight.w700),
        titleMedium: TextStyle(color: textPrimary, fontWeight: FontWeight.w600),
        bodyMedium: TextStyle(color: textPrimary),
        bodySmall: TextStyle(color: textMuted),
      ),
    );
  }
}

class DeckMotion {
  static const Duration springFast = Duration(milliseconds: 240);
  static const Duration springStandard = Duration(milliseconds: 340);
  static const Curve springCurve = Curves.easeOutBack;
  static const Curve smoothCurve = Curves.easeOutCubic;
}
