import 'package:flutter/material.dart';

/// The web admin's tokens, one to one (`kebo-drive-management-web/src/styles.css`):
/// dark panels for the fixed chrome, light sheets for the work, rules instead of shadows,
/// radius 0, Barlow / Barlow Condensed. The office should feel at home coming from the web.
class AppColors {
  AppColors._();

  static const panel900 = Color(0xFF0C1820);
  static const panel800 = Color(0xFF122530);
  static const panel750 = Color(0xFF16303D);
  static const panel700 = Color(0xFF1B3543);
  static const panel600 = Color(0xFF23495D);
  static const panelInk = Color(0xFFE8EDF0);
  static const panelDim = Color(0xFFA9BCC7);

  static const sheet000 = Color(0xFFFFFFFF);
  static const sheet050 = Color(0xFFF2F5F6);
  static const sheet100 = Color(0xFFE6EBEE);
  static const rule = Color(0xFFCBD5DA);
  static const ruleFirm = Color(0xFF9FB0B9);
  static const ink900 = Color(0xFF0C1820);
  static const ink600 = Color(0xFF4A5F6B);
  static const ink400 = Color(0xFF5D707B);

  static const signalRed = Color(0xFFB3232A);
  static const signalAmber = Color(0xFF8A5300);
  static const signalGreen = Color(0xFF15704C);
  static const signalBlue = Color(0xFF1A5C96);
  static const signalBlueDeep = Color(0xFF134A79);
  static const signalViolet = Color(0xFF5F3A8F);
  static const tintRed = Color(0xFFF6D6D4);
  static const tintAmber = Color(0xFFF6E3C2);
  static const tintGreen = Color(0xFFD4EBDF);
  static const tintBlue = Color(0xFFD9E6F2);
  static const tintViolet = Color(0xFFEBE2F4);
}

const condensed = 'BarlowCondensed';
const sans = 'Barlow';

/// Tabular figures for times and numbers, as on the web.
const tabular = [FontFeature.tabularFigures()];

ThemeData buildAppTheme() {
  const scheme = ColorScheme.light(
    primary: AppColors.signalBlue,
    onPrimary: Colors.white,
    secondary: AppColors.signalGreen,
    onSecondary: Colors.white,
    error: AppColors.signalRed,
    onError: Colors.white,
    surface: AppColors.sheet000,
    onSurface: AppColors.ink900,
  );
  const square = RoundedRectangleBorder(borderRadius: BorderRadius.zero);
  const buttonText = TextStyle(fontFamily: condensed, fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 0.4);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.sheet050,
    fontFamily: sans,
    dividerColor: AppColors.rule,
    dividerTheme: const DividerThemeData(color: AppColors.rule, thickness: 1, space: 1),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.panel900,
      foregroundColor: AppColors.panelInk,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontFamily: condensed, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: AppColors.panelInk),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.panel900,
      indicatorColor: AppColors.panel600,
      indicatorShape: square,
      height: 64,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: condensed,
          fontSize: 13,
          letterSpacing: 0.8,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? Colors.white : AppColors.panelDim,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(color: states.contains(WidgetState.selected) ? Colors.white : AppColors.panelDim),
      ),
    ),
    cardTheme: const CardThemeData(
      color: AppColors.sheet000,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero, side: BorderSide(color: AppColors.rule)),
    ),
    textTheme: const TextTheme(
      headlineSmall: TextStyle(fontFamily: condensed, fontSize: 24, fontWeight: FontWeight.w700, color: AppColors.ink900),
      titleLarge: TextStyle(fontFamily: condensed, fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.ink900),
      titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.ink900),
      bodyLarge: TextStyle(fontSize: 16, color: AppColors.ink900, height: 1.35),
      bodyMedium: TextStyle(fontSize: 15, color: AppColors.ink900, height: 1.35),
      bodySmall: TextStyle(fontSize: 13, color: AppColors.ink600, height: 1.35),
      labelLarge: TextStyle(fontFamily: condensed, fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0.4),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.signalBlue,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 52),
        shape: square,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.ink900,
        side: const BorderSide(color: AppColors.ruleFirm),
        minimumSize: const Size(64, 52),
        shape: square,
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.signalBlue,
        minimumSize: const Size(48, 48),
        shape: square,
        textStyle: const TextStyle(fontFamily: condensed, fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: AppColors.sheet000,
      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      labelStyle: TextStyle(fontSize: 15, color: AppColors.ink600),
      border: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: AppColors.ruleFirm)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: AppColors.ruleFirm)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: AppColors.signalBlue, width: 2)),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: AppColors.sheet000, shape: square),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: AppColors.sheet000, shape: square),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppColors.panel900,
      contentTextStyle: TextStyle(color: AppColors.panelInk, fontSize: 15),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

/// An upper-case section caption, like the web's "UTAK", "ÁTVÉTELI JKV.".
class Caption extends StatelessWidget {
  const Caption(this.text, {super.key, this.color = AppColors.ink600});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
        text.toUpperCase(),
        style: TextStyle(fontFamily: condensed, fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 1.0, color: color),
      );
}

/// The test build's mark in the top bar (instead of a ribbon over the account button).
class TestTag extends StatelessWidget {
  const TestTag({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        color: AppColors.signalAmber,
        child: const Text('TESZT', style: TextStyle(fontFamily: condensed, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1, color: Colors.white)),
      );
}
