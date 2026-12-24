import 'package:flutter/material.dart';

/// Midnight Romance + Electric Coral.
class VeoColors {
  static const bg = Color(0xFF0B0911);
  static const surface = Color(0xFF191420);
  static const surfaceHi = Color(0xFF241C2E);
  static const pink = Color(0xFFFF4778);
  static const violet = Color(0xFFA66BFF);
  static const champagne = Color(0xFFF3D7BD);
  static const white = Color(0xFFFFFFFF);
  static const muted = Color(0xFFA79DB5);

  static const brand = LinearGradient(
    colors: [pink, violet],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const gold = LinearGradient(
    colors: [champagne, Color(0xFFE0A96D)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: VeoColors.pink,
    brightness: b,
    primary: VeoColors.pink,
    secondary: VeoColors.violet,
    tertiary: VeoColors.champagne,
    surface: dark ? VeoColors.surface : const Color(0xFFFFF8F9),
  );
  final base = dark ? Typography.whiteMountainView : Typography.blackMountainView;
  // Typography's default dark styles use 70% white for some roles, which looked grey on the dark theme.
  final text = dark ? base.apply(bodyColor: Colors.white, displayColor: Colors.white) : base;
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? VeoColors.bg : const Color(0xFFFFF2F5),
    textTheme: text.copyWith(
      displaySmall: text.displaySmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1),
      headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
    appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, elevation: 0, centerTitle: false),
    cardTheme: CardThemeData(
      color: dark ? VeoColors.surface : Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? VeoColors.surfaceHi : Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: dark ? VeoColors.surfaceHi : Colors.white,
      selectedColor: VeoColors.pink.withValues(alpha: 0.25),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? VeoColors.surface : Colors.white,
      indicatorColor: VeoColors.pink.withValues(alpha: 0.2),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
