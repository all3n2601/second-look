import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/theme/app_theme.dart';
import 'package:second_look/theme/tokens.dart';

import '../support/load_fonts.dart';

double _channel(double c) =>
    c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double _luminance(Color c) =>
    0.2126 * _channel(c.r) + 0.7152 * _channel(c.g) + 0.0722 * _channel(c.b);

double contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  final hi = math.max(la, lb), lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test('Pebble palette values match the spec', () {
    expect(Tokens.bg, const Color(0xFFEEF3FF));
    expect(Tokens.surface, const Color(0xFFFFFFFF));
    expect(Tokens.ink, const Color(0xFF12203F));
    expect(Tokens.muted, const Color(0xFF5B6B8C));
    expect(Tokens.use, const Color(0xFF16A36B));
    expect(Tokens.give, const Color(0xFF3B6BFF));
    expect(Tokens.toss, const Color(0xFFF59E0B));
    expect(Tokens.error, const Color(0xFFD13B2E));
  });

  test('tier helpers map use/give/toss to the Pebble colours', () {
    expect(Tokens.tierColor(Tier.use), Tokens.use);
    expect(Tokens.tierColor(Tier.give), Tokens.give);
    expect(Tokens.tierColor(Tier.toss), Tokens.toss);
    expect(Tokens.tierTint(Tier.use), Tokens.useTint);
    expect(Tokens.tierInk(Tier.toss), Tokens.tossInk);
  });

  test('amber fill takes dark ink, never white', () {
    expect(Tokens.onTier(Tier.toss), isNot(Colors.white));
    expect(
      contrast(Tokens.onTier(Tier.toss), Tokens.toss),
      greaterThanOrEqualTo(4.5),
    );
  });

  test('onTier text is legible on every tier fill (large bold text, 3:1)', () {
    for (final t in Tier.values) {
      final ratio = contrast(Tokens.onTier(t), Tokens.tierColor(t));
      expect(ratio, greaterThanOrEqualTo(3.0), reason: '$t ratio $ratio');
    }
  });

  test('tier ink is legible on its tint (4.5:1) and on white (4.5:1)', () {
    for (final t in Tier.values) {
      expect(
        contrast(Tokens.tierInk(t), Tokens.tierTint(t)),
        greaterThanOrEqualTo(4.5),
        reason: '$t on tint',
      );
      expect(
        contrast(Tokens.tierInk(t), Tokens.surface),
        greaterThanOrEqualTo(4.5),
        reason: '$t on white',
      );
    }
  });

  test('muted text is 4.5:1 on white and on the page ground', () {
    expect(contrast(Tokens.muted, Tokens.surface), greaterThanOrEqualTo(4.5));
    expect(contrast(Tokens.muted, Tokens.bg), greaterThanOrEqualTo(4.5));
  });

  testWidgets('buildTheme uses Nunito and the pale ground', (tester) async {
    final theme = buildTheme();
    expect(theme.scaffoldBackgroundColor, Tokens.bg);
    expect(theme.textTheme.bodyMedium?.fontFamily, Tokens.fontFamily);
    expect(theme.textTheme.bodyMedium?.fontSize, 15);
    expect(theme.textTheme.bodyMedium?.fontWeight, FontWeight.w700);
    expect(theme.textTheme.headlineMedium?.fontWeight, FontWeight.w900);
    expect(theme.textTheme.bodyMedium?.color, Tokens.ink);
    final btn = theme.filledButtonTheme.style!;
    expect(btn.backgroundColor?.resolve({}), Tokens.ink);
    expect(btn.minimumSize?.resolve({})?.height, greaterThanOrEqualTo(44));
    expect(btn.elevation?.resolve({}), 0);
  });

  testWidgets('bundled Nunito renders distinct weights', (tester) async {
    await loadAppFonts();
    double width(FontWeight w) => (TextPainter(
      text: TextSpan(
        text: 'Second Look Pebble',
        style: TextStyle(
          fontFamily: Tokens.fontFamily,
          fontSize: 40,
          fontWeight: w,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout()).width;
    // Heavier weights are wider; equal widths would mean the wght axis is not
    // applied (or the font failed to load and fell back to Ahem).
    final ws = [
      for (final w in [FontWeight.w600, FontWeight.w800, FontWeight.w900])
        width(w),
    ];
    expect(ws[1], greaterThan(ws[0]));
    expect(ws[2], greaterThan(ws[1]));
  });
}
