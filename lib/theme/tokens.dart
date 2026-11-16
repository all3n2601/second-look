import 'package:flutter/material.dart';

import '../core/models.dart';

/// Disposition Tag design tokens (see design/screens.html).
class Tokens {
  const Tokens._();

  static const Color paper = Color(0xFFE8EBE4);
  static const Color paper2 = Color(0xFFDAE0D3);
  static const Color card = Color(0xFFF5F7F1);
  static const Color ink = Color(0xFF1F2A27);
  static const Color ink2 = Color(0xFF4F5C57);
  static const Color use = Color(0xFF2F7A52);
  static const Color give = Color(0xFF2F5FD0);
  static const Color toss = Color(0xFFF2A900);
  static const Color red = Color(0xFFD13B2E);

  /// Darker amber used for toss-colored ink (stamp text) on light surfaces,
  /// as in the design's `.stamp.c-toss`. Not for use as a fill.
  static const Color tossInk = Color(0xFFB07C00);

  /// Camera view ground and the dark bottom nav under it (design `.nav.d`).
  static const Color camBackground = Color(0xFF0E1411);
  static const Color camMuted = Color(0xFF8E9A94);
  static const Color camBorder = Color(0xFF2A332E);

  /// Ground of the amber warning banner (design's `.banner`).
  static const Color warnBanner = Color(0xFFF7E3A6);

  static const String displayFont = 'BigShoulders';
  static const String bodyFont = 'PublicSans';

  static Color tierColor(Tier t) => switch (t) {
        Tier.use => use,
        Tier.give => give,
        Tier.toss => toss,
      };

  /// Text/icon color to place on top of [tierColor].
  static Color onTier(Tier t) => switch (t) {
        Tier.use => Colors.white,
        Tier.give => Colors.white,
        Tier.toss => ink,
      };

  /// Tier color for ink drawn directly on paper/card (e.g. stamps).
  static Color stampColor(Tier t) => switch (t) {
        Tier.use => use,
        Tier.give => give,
        Tier.toss => tossInk,
      };
}
