import 'package:flutter/material.dart';

import 'tokens.dart';

TextStyle _t(
  double size,
  FontWeight weight, {
  Color color = Tokens.ink,
  double height = 1.3,
}) => TextStyle(
  fontFamily: Tokens.fontFamily,
  fontSize: size,
  fontWeight: weight,
  height: height,
  color: color,
);

/// Pebble theme: Nunito everywhere, weights through FontWeight (the engine
/// maps them onto the variable font's `wght` axis; see tokens_test.dart).
ThemeData buildTheme() {
  const scheme = ColorScheme.light(
    primary: Tokens.ink,
    onPrimary: Colors.white,
    secondary: Tokens.give,
    onSecondary: Colors.white,
    surface: Tokens.surface,
    onSurface: Tokens.ink,
    error: Tokens.error,
    onError: Colors.white,
    surfaceTint: Colors.transparent,
  );

  final textTheme = TextTheme(
    displayLarge: _t(54, FontWeight.w900, height: 1.05),
    displayMedium: _t(44, FontWeight.w900, height: 1.05),
    displaySmall: _t(36, FontWeight.w900, height: 1.1),
    headlineLarge: _t(30, FontWeight.w900, height: 1.1),
    headlineMedium: _t(27, FontWeight.w900, height: 1.12),
    headlineSmall: _t(23, FontWeight.w900, height: 1.15),
    titleLarge: _t(20, FontWeight.w900, height: 1.2),
    titleMedium: _t(17, FontWeight.w800, height: 1.25),
    titleSmall: _t(15, FontWeight.w800, height: 1.25),
    bodyLarge: _t(17, FontWeight.w700, height: 1.4),
    bodyMedium: _t(15, FontWeight.w700, height: 1.4),
    bodySmall: _t(13, FontWeight.w700, height: 1.35, color: Tokens.muted),
    labelLarge: _t(15, FontWeight.w800),
    labelMedium: _t(13, FontWeight.w800),
    labelSmall: _t(12, FontWeight.w800),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Tokens.bg,
    canvasColor: Tokens.bg,
    fontFamily: Tokens.fontFamily,
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    shadowColor: Colors.transparent,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    appBarTheme: AppBarTheme(
      backgroundColor: Tokens.bg,
      foregroundColor: Tokens.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: _t(20, FontWeight.w900),
    ),
    cardTheme: const CardThemeData(
      color: Tokens.surface,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: const WidgetStatePropertyAll(Tokens.ink),
        foregroundColor: const WidgetStatePropertyAll(Colors.white),
        minimumSize: const WidgetStatePropertyAll(Size(64, 54)),
        elevation: const WidgetStatePropertyAll(0),
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        ),
        textStyle: WidgetStatePropertyAll(_t(17, FontWeight.w900)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: const WidgetStatePropertyAll(Tokens.giveInk),
        minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
        textStyle: WidgetStatePropertyAll(_t(15, FontWeight.w800)),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Tokens.use : Tokens.track,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Tokens.ink,
      contentTextStyle: _t(15, FontWeight.w700, color: Colors.white),
      behavior: SnackBarBehavior.floating,
      shape: const StadiumBorder(),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Tokens.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(Tokens.rSheet),
        ),
      ),
    ),
    dividerTheme: const DividerThemeData(color: Tokens.track, space: 1),
  );
}
