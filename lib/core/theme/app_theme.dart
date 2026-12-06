import 'package:flutter/material.dart';

/// Soft, raised "calm dashboard" look: cool gray canvas, floating rounded
/// cards with diffuse shadows, periwinkle-blue accent, pill controls.
class AppTheme {
  AppTheme._();

  /// Periwinkle blue. Calm, not purple.
  static const _seed = Color(0xFF5B7CFA);

  /// ADHD-friendly tap floor used across primary actions.
  static const double minTap = 56;

  /// Corner radius shared by cards and sheets.
  static const double radius = 24;

  static ThemeData get light => _theme(
    ColorScheme.fromSeed(seedColor: _seed).copyWith(
      primary: _seed,
      onPrimary: Colors.white,
      surface: const Color(0xFFF8FAFD),
      onSurface: const Color(0xFF1C2233),
      onSurfaceVariant: const Color(0xFF7D879C),
      surfaceContainerLowest: const Color(0xFFEEF1F7),
    ),
    shadow: const Color(0xFFA9B6CF),
  );

  static ThemeData get dark => _theme(
    ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF8099FF),
      onPrimary: const Color(0xFF0E1530),
      surface: const Color(0xFF20263A),
      onSurface: const Color(0xFFE6E9F2),
      onSurfaceVariant: const Color(0xFF98A1B6),
      surfaceContainerLowest: const Color(0xFF161B29),
    ),
    shadow: Colors.black,
  );

  static ThemeData _theme(ColorScheme colorScheme, {required Color shadow}) {
    final canvas = colorScheme.surfaceContainerLowest;
    const pill = StadiumBorder();
    const buttonText = TextStyle(fontSize: 16, fontWeight: FontWeight.w600);
    final base = ThemeData(colorScheme: colorScheme, useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: canvas,
      textTheme: base.textTheme.copyWith(
        displayLarge: base.textTheme.displayLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -1.5,
        ),
        headlineMedium: base.textTheme.headlineMedium?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        headlineSmall: base.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      appBarTheme: AppBarTheme(
        centerTitle: true,
        backgroundColor: canvas,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 6,
        margin: EdgeInsets.zero,
        color: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: shadow.withValues(alpha: 0.35),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, minTap),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          textStyle: buttonText,
          shape: pill,
          elevation: 4,
          shadowColor: colorScheme.primary.withValues(alpha: 0.5),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, minTap),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          textStyle: buttonText,
          shape: pill,
          backgroundColor: colorScheme.surface,
          foregroundColor: colorScheme.onSurface,
          side: BorderSide.none,
          elevation: 4,
          shadowColor: shadow.withValues(alpha: 0.35),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(64, minTap),
          textStyle: buttonText,
          shape: pill,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        shape: const CircleBorder(),
        extendedPadding: const EdgeInsets.symmetric(horizontal: 20),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(18)),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant.withValues(alpha: 0.4),
      ),
    );
  }
}
