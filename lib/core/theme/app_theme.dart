import 'package:flutter/material.dart';

import '../widgets/soft_widgets.dart';

/// Neumorphic "calm dashboard" look: surfaces share the cool-gray canvas and
/// get depth from paired highlight/shade shadows ([NeuBorder]), inset wells
/// for inputs, gradient pill buttons with a blue glow.
class AppTheme {
  AppTheme._();

  /// Periwinkle blue. Calm, not purple.
  static const _seed = Color(0xFF5B7CFA);

  /// Coral red from the Dribbble palette; replaces Material's harsh default error.
  static const _coral = Color(0xFFF2706B);

  /// ADHD-friendly tap floor used across primary actions.
  static const double minTap = 56;

  /// Corner radius shared by cards and sheets.
  static const double radius = 24;

  /// Lit top-left to base colour: primary buttons and the create button.
  static LinearGradient primaryGradient(Color primary) => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color.lerp(primary, Colors.white, 0.22)!, primary],
  );

  static ThemeData get light => _theme(
    ColorScheme.fromSeed(seedColor: _seed).copyWith(
      primary: _seed,
      onPrimary: Colors.white,
      error: _coral,
      onError: Colors.white,
      surface: const Color(0xFFEDF1F7),
      onSurface: const Color(0xFF1C2233),
      onSurfaceVariant: const Color(0xFF7D879C),
      surfaceContainerLowest: const Color(0xFFEDF1F7),
    ),
    light: NeuColors.lightLight,
    shade: NeuColors.lightShade,
  );

  static ThemeData get dark => _theme(
    ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF8099FF),
      onPrimary: const Color(0xFF0E1530),
      error: _coral,
      onError: Colors.white,
      surface: const Color(0xFF1F2536),
      onSurface: const Color(0xFFE6E9F2),
      onSurfaceVariant: const Color(0xFF98A1B6),
      surfaceContainerLowest: const Color(0xFF1F2536),
    ),
    light: NeuColors.darkLight,
    shade: NeuColors.darkShade,
  );

  static ThemeData _theme(
    ColorScheme colorScheme, {
    required Color light,
    required Color shade,
  }) {
    final canvas = colorScheme.surfaceContainerLowest;
    const pill = StadiumBorder();
    final raised = NeuBorder(light: light, shade: shade, radius: radius);
    final raisedPill = NeuBorder(
      light: light,
      shade: shade,
      radius: 999,
      depth: 8,
    );
    final well = NeuInputBorder(light: light, shade: shade);
    final primary = colorScheme.primary;
    final gradient = primaryGradient(primary);
    const buttonText = TextStyle(
      fontFamily: 'PlusJakartaSans',
      fontSize: 16,
      fontWeight: FontWeight.w700,
    );
    final base = ThemeData(
      colorScheme: colorScheme,
      useMaterial3: true,
      fontFamily: 'PlusJakartaSans',
    );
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
          fontFamily: 'PlusJakartaSans',
          color: colorScheme.onSurface,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: canvas,
        surfaceTintColor: Colors.transparent,
        // Clipping would cut off the neumorphic shadows painted outside.
        clipBehavior: Clip.none,
        shape: raised,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: canvas,
        surfaceTintColor: Colors.transparent,
        shape: raised,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: NeuBorder(light: light, shade: shade, radius: 18),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style:
            FilledButton.styleFrom(
              minimumSize: const Size(64, minTap),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              textStyle: buttonText,
              shape: pill,
              elevation: 8,
              shadowColor: primary.withValues(alpha: 0.55),
            ).copyWith(
              backgroundBuilder: (context, states, child) =>
                  states.contains(WidgetState.disabled)
                  ? child!
                  : DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: pill,
                        gradient: gradient,
                      ),
                      child: child,
                    ),
            ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, minTap),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          textStyle: buttonText,
          shape: raisedPill,
          backgroundColor: canvas,
          foregroundColor: colorScheme.onSurface,
          side: BorderSide.none,
          elevation: 0,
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
        backgroundColor: primary,
        foregroundColor: colorScheme.onPrimary,
        elevation: 8,
        highlightElevation: 4,
        shape: const CircleBorder(),
        extendedPadding: const EdgeInsets.symmetric(horizontal: 20),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: canvas,
        border: well,
        enabledBorder: well,
        focusedBorder: well.copyWith(
          borderSide: BorderSide(color: primary, width: 1.5),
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
