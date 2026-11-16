import 'package:flutter/material.dart';

import 'tokens.dart';

TextStyle _body(double size, FontWeight weight, {Color color = Tokens.ink}) =>
    TextStyle(
      fontFamily: Tokens.bodyFont,
      fontSize: size,
      fontWeight: weight,
      height: 1.45,
      color: color,
    );

TextStyle _display(double size, FontWeight weight) => TextStyle(
      fontFamily: Tokens.displayFont,
      fontSize: size,
      fontWeight: weight,
      height: 1.0,
      letterSpacing: size * 0.01,
      color: Tokens.ink,
    );

/// App theme. Weights go through FontWeight, which the engine maps onto the
/// `wght` axis of the bundled variable fonts (verified in tokens_test.dart).
ThemeData buildTheme() {
  const scheme = ColorScheme.light(
    primary: Tokens.ink,
    onPrimary: Tokens.paper,
    secondary: Tokens.use,
    onSecondary: Colors.white,
    surface: Tokens.card,
    onSurface: Tokens.ink,
    error: Tokens.red,
    onError: Colors.white,
    surfaceTint: Colors.transparent,
  );

  final textTheme = TextTheme(
    displayLarge: _display(64, FontWeight.w900),
    displayMedium: _display(56, FontWeight.w900),
    displaySmall: _display(40, FontWeight.w900),
    headlineLarge: _display(34, FontWeight.w800),
    headlineMedium: _display(28, FontWeight.w800),
    headlineSmall: _display(22, FontWeight.w800),
    titleLarge: _body(22, FontWeight.w700).copyWith(height: 1.2),
    titleMedium: _body(17, FontWeight.w600),
    titleSmall: _body(15, FontWeight.w600),
    bodyLarge: _body(17, FontWeight.w400),
    bodyMedium: _body(15, FontWeight.w400),
    bodySmall: _body(13, FontWeight.w400, color: Tokens.ink2),
    labelLarge: _body(15, FontWeight.w600),
    labelMedium: _body(13, FontWeight.w600),
    labelSmall: _body(12, FontWeight.w600),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Tokens.paper,
    canvasColor: Tokens.paper,
    fontFamily: Tokens.bodyFont,
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    shadowColor: Colors.transparent,
    splashFactory: NoSplash.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: Tokens.paper,
      foregroundColor: Tokens.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: _body(17, FontWeight.w600),
    ),
    cardTheme: const CardThemeData(
      color: Tokens.card,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: const WidgetStatePropertyAll(Tokens.ink),
        foregroundColor: const WidgetStatePropertyAll(Tokens.paper),
        minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
        elevation: const WidgetStatePropertyAll(0),
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 24, vertical: 12)),
        textStyle: WidgetStatePropertyAll(_body(15, FontWeight.w600)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Tokens.paper,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Tokens.paper2,
      labelTextStyle: WidgetStatePropertyAll(_body(12, FontWeight.w600)),
    ),
    dividerTheme: const DividerThemeData(color: Tokens.paper2, space: 1),
  );
}

/// Dark bottom navigation shown while the camera is the Scan tab's background
/// (design `.nav.d`): near-black ground, muted idle items, paper-coloured
/// selected item.
NavigationBarThemeData cameraNavTheme() => NavigationBarThemeData(
  backgroundColor: Tokens.camBackground,
  elevation: 0,
  surfaceTintColor: Colors.transparent,
  indicatorColor: Tokens.camBorder,
  labelTextStyle: WidgetStateProperty.resolveWith(
    (states) => _body(
      12,
      FontWeight.w600,
      color: states.contains(WidgetState.selected)
          ? Tokens.paper
          : Tokens.camMuted,
    ),
  ),
  iconTheme: WidgetStateProperty.resolveWith(
    (states) => IconThemeData(
      color: states.contains(WidgetState.selected)
          ? Tokens.paper
          : Tokens.camMuted,
    ),
  ),
);
