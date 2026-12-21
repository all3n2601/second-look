import 'package:flutter/material.dart';

import '../core/models.dart';

/// Pebble design tokens (see docs/superpowers/specs/2026-11-18-pebble-ui-design.md
/// and the "A · Pebble" tab of design/directions.html). This is the only file
/// that may hold raw colour values.
class Tokens {
  const Tokens._();

  // --- Ground, surface and ink --------------------------------------------
  static const Color bg = Color(0xFFEEF3FF);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color ink = Color(0xFF12203F);
  static const Color muted = Color(0xFF5B6B8C);
  static const Color faint = Color(0xFF8A97B3);

  /// Slightly deeper blue-grey for tracks and pressed states.
  static const Color track = Color(0xFFDDE6FB);

  // --- Tier colours --------------------------------------------------------
  static const Color use = Color(0xFF16A36B);
  static const Color useTint = Color(0xFFDDF6EA);
  static const Color useInk = Color(0xFF0C7A50);

  static const Color give = Color(0xFF3B6BFF);
  static const Color giveTint = Color(0xFFE3EAFF);
  static const Color giveInk = Color(0xFF2A4FD0);

  static const Color toss = Color(0xFFF59E0B);
  static const Color tossTint = Color(0xFFFFF0CC);
  static const Color tossInk = Color(0xFF9A5B00);

  /// Dark ink for text on an amber fill (never white on amber).
  static const Color onToss = Color(0xFF2B1B00);

  static const Color error = Color(0xFFD13B2E);
  static const Color errorTint = Color(0xFFFCE3E0);

  // --- Fonts ---------------------------------------------------------------
  static const String fontFamily = 'Nunito';

  // --- Radii ---------------------------------------------------------------
  static const double rSheet = 34;
  static const double rHero = 30;
  static const double rCardLg = 26;
  static const double rCard = 22;
  static const double rPill = 999;

  // --- Layout --------------------------------------------------------------
  static const double pagePad = 20;
  static const double minTap = 44;

  // --- Tier helpers --------------------------------------------------------
  static Color tierColor(Tier t) => switch (t) {
    Tier.use => use,
    Tier.give => give,
    Tier.toss => toss,
  };

  static Color tierTint(Tier t) => switch (t) {
    Tier.use => useTint,
    Tier.give => giveTint,
    Tier.toss => tossTint,
  };

  /// Readable coloured ink for text/icons on a white or tint surface.
  static Color tierInk(Tier t) => switch (t) {
    Tier.use => useInk,
    Tier.give => giveInk,
    Tier.toss => tossInk,
  };

  /// Text/icon colour to place on top of the solid [tierColor] fill.
  static Color onTier(Tier t) => switch (t) {
    Tier.use => Colors.white,
    Tier.give => Colors.white,
    Tier.toss => onToss,
  };

  /// Soft coloured shadow: the shadow takes the hue of the thing it lifts.
  static List<BoxShadow> shadow(
    Color hue, {
    double blur = 24,
    double dy = 10,
    double alpha = 0.18,
  }) => [
    BoxShadow(
      color: hue.withValues(alpha: alpha),
      blurRadius: blur,
      offset: Offset(0, dy),
    ),
  ];

  /// Default cool shadow for white cards.
  static List<BoxShadow> get cardShadow =>
      shadow(const Color(0xFF2846A0), blur: 20, dy: 8, alpha: 0.10);

  // --- Legacy names (old "Disposition Tag" code still references these) ----
  // Mapped onto Pebble values; migrate screens off them and delete.
  static const Color paper = bg;
  static const Color paper2 = track;
  static const Color card = surface;
  static const Color ink2 = muted;
  static const Color red = error;
  static const Color camBackground = Color(0xFF0B1430);
  static const Color camMuted = faint;
  static const Color camBorder = Color(0xFF1E2A4D);
  static const Color warnBanner = tossTint;
  static const String displayFont = fontFamily;
  static const String bodyFont = fontFamily;
  static Color stampColor(Tier t) => tierInk(t);
}
