import 'package:flutter/material.dart';

/// Colours from the approved design canvas.
abstract final class C {
  static const ground = Color(0xFFF6F5F2);
  static const sidebar = Color(0xFFEDEBE6);
  static const ink = Color(0xFF1B1B1A);
  static const secondary = Color(0xFF5F5E5A);
  static const accent = Color(0xFFB45309);
  static const accentText = Color(0xFF9A4A0B);
  static const selected = Color(0xFFFDF0E1);
  static const ok = Color(0xFF1F5E36);
  static const okBg = Color(0xFFE6F2EA);
  static const issue = Color(0xFF8A3A08);
  static const issueBg = Color(0xFFFBE3D2);
  static const border = Color(0xFFE2DFD8);
  static const control = Color(0xFFD9D6CF);
  static const rowBorder = Color(0xFFEFEDE8);
  static const panel = Color(0xFFFFFFFF);
  static const subtle = Color(0xFFFAF9F7);
  static const pane = Color(0xFFFBFAF8);
  static const warnBg = Color(0xFFFFF8EF);
  static const warnBorder = Color(0xFFF1D9BD);
  static const dark = Color(0xFF1B1B1A);
  static const darkButton = Color(0xFF34332F);
}

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: C.accent,
    primary: C.accent,
    surface: C.panel,
    onSurface: C.ink,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: C.ground,
    dividerColor: C.border,
    textTheme: const TextTheme(
      bodyMedium: TextStyle(fontSize: 14, color: C.ink),
      bodySmall: TextStyle(fontSize: 12, color: C.secondary),
      titleLarge: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: C.ink,
      ),
      titleMedium: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: C.ink,
      ),
      titleSmall: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: C.ink,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.accent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.ink,
        side: const BorderSide(color: C.control),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: C.accentText),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? C.accent : null,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: C.panel,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: C.control),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: C.control),
      ),
    ),
  );
}

/// Text style for dropdowns (Material uses the larger titleMedium by default).
const dropStyle = TextStyle(fontSize: 14, color: C.ink);

/// "white lamp" → "White lamp"; drops the "Hue " product prefix.
String modelLabel(String model) {
  final m = model.replaceFirst('Hue ', '');
  return m.isEmpty ? m : m[0].toUpperCase() + m.substring(1);
}
