import 'package:flutter/material.dart';

/// Ocean Teal colors shared by every MediAI screen.
abstract final class MediColors {
  static const lightBackground = Color(0xFFF5F8F7);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightPrimary = Color(0xFF356F69);
  static const lightText = Color(0xFF203A37);
  static const lightSecondary = Color(0xFFE2EEEB);

  static const darkBackground = Color(0xFF111F21);
  static const darkSurface = Color(0xFF1D2D30);
  static const darkPrimary = Color(0xFF82B2AC);
  static const darkText = Color(0xFFE9F3F1);
  static const darkSecondary = Color(0xFF324B4D);
  static const darkButtonText = Color(0xFF112523);
}

abstract final class MediTheme {
  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final background =
        dark ? MediColors.darkBackground : MediColors.lightBackground;
    final surface = dark ? MediColors.darkSurface : MediColors.lightSurface;
    final primary = dark ? MediColors.darkPrimary : MediColors.lightPrimary;
    final text = dark ? MediColors.darkText : MediColors.lightText;
    final secondary =
        dark ? MediColors.darkSecondary : MediColors.lightSecondary;
    final buttonText = dark ? MediColors.darkButtonText : Colors.white;
    final base = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
      surface: surface,
    );
    final scheme = base.copyWith(
      primary: primary,
      onPrimary: buttonText,
      secondary: primary,
      onSecondary: buttonText,
      surface: surface,
      onSurface: text,
      onSurfaceVariant: text,
      primaryContainer: secondary,
      onPrimaryContainer: text,
      secondaryContainer: secondary,
      onSecondaryContainer: text,
      surfaceContainerLowest: background,
      surfaceContainerLow: surface,
      surfaceContainer: surface,
      surfaceContainerHigh: secondary,
      surfaceContainerHighest: secondary,
      outline: dark ? const Color(0xFF718B88) : const Color(0xFF829B96),
      outlineVariant: dark ? const Color(0xFF405A5C) : const Color(0xFFCBDAD6),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      visualDensity: VisualDensity.standard,
      textTheme: ThemeData(brightness: brightness).textTheme.apply(
            bodyColor: text,
            displayColor: text,
          ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: dark ? 1 : 0,
        shadowColor: const Color(0x1A203A37),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        margin: const EdgeInsets.only(bottom: 12),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        labelStyle: TextStyle(color: text),
        helperStyle: TextStyle(color: text.withValues(alpha: 0.78)),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.error, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          foregroundColor: buttonText,
          backgroundColor: primary,
          minimumSize: const Size(0, 52),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          minimumSize: const Size(0, 48),
          side: BorderSide(color: primary),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: text,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: secondary,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        height: 72,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? MediColors.darkSurface : MediColors.lightText,
        contentTextStyle: TextStyle(color: dark ? text : Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
      }),
    );
  }
}

extension MediThemeContext on BuildContext {
  Color get mediPrimary => Theme.of(this).colorScheme.primary;
  Color get mediText => Theme.of(this).colorScheme.onSurface;
}
