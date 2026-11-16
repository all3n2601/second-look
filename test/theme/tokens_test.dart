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
  test('tierColor maps use/give/toss to the token colors', () {
    expect(Tokens.tierColor(Tier.use), Tokens.use);
    expect(Tokens.tierColor(Tier.give), Tokens.give);
    expect(Tokens.tierColor(Tier.toss), Tokens.toss);
    expect(Tokens.use, const Color(0xFF2F7A52));
    expect(Tokens.give, const Color(0xFF2F5FD0));
    expect(Tokens.toss, const Color(0xFFF2A900));
    expect(Tokens.paper, const Color(0xFFE8EBE4));
    expect(Tokens.ink, const Color(0xFF1F2A27));
  });

  test('onTier text meets 4.5:1 contrast on every tier color', () {
    for (final t in Tier.values) {
      final ratio = contrast(Tokens.onTier(t), Tokens.tierColor(t));
      expect(ratio, greaterThanOrEqualTo(4.5), reason: '$t ratio $ratio');
    }
  });

  test('onTier is ink on toss and white on use/give', () {
    expect(Tokens.onTier(Tier.toss), Tokens.ink);
    expect(Tokens.onTier(Tier.use), Colors.white);
    expect(Tokens.onTier(Tier.give), Colors.white);
  });

  test('stamp ink for every tier has 3:1 contrast on paper', () {
    for (final t in Tier.values) {
      final ratio = contrast(Tokens.stampColor(t), Tokens.paper);
      expect(ratio, greaterThanOrEqualTo(3.0), reason: '$t ratio $ratio');
    }
  });

  testWidgets('buildTheme uses PublicSans and paper background',
      (tester) async {
    final theme = buildTheme();
    expect(theme.scaffoldBackgroundColor, Tokens.paper);
    expect(theme.textTheme.bodyMedium?.fontFamily, Tokens.bodyFont);
    expect(theme.textTheme.bodyMedium?.fontSize, 15);
    expect(theme.textTheme.bodySmall?.fontSize, 13);
    expect(theme.textTheme.titleLarge?.fontSize, 22);
    expect(theme.textTheme.bodyMedium?.color, Tokens.ink);
    final btn = theme.filledButtonTheme.style!;
    expect(btn.backgroundColor?.resolve({}), Tokens.ink);
    expect(btn.foregroundColor?.resolve({}), Tokens.paper);
    expect(btn.minimumSize?.resolve({})?.height, 48);
    expect(btn.elevation?.resolve({}), 0);
  });

  testWidgets('bundled variable fonts render distinct weights',
      (tester) async {
    await loadAppFonts();
    final theme = buildTheme();
    double width(TextStyle base, FontWeight w) {
      final tp = TextPainter(
        text: TextSpan(
          text: 'Second Look USE GIVE TOSS',
          style: base.copyWith(fontSize: 40, fontWeight: w),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      return tp.width;
    }

    // Heavier weights are wider; equal widths would mean the wght axis is
    // not applied (or the font failed to load and fell back to Ahem).
    final body = theme.textTheme.bodyMedium!;
    final ps = [
      for (final w in [FontWeight.w400, FontWeight.w600, FontWeight.w700])
        width(body, w)
    ];
    expect(ps[1], greaterThan(ps[0]));
    expect(ps[2], greaterThan(ps[1]));
    final display = const TextStyle(fontFamily: Tokens.displayFont);
    final bs = [
      for (final w in [FontWeight.w800, FontWeight.w900]) width(display, w)
    ];
    expect(bs[1], greaterThan(bs[0]));
    // Explicit FontVariation also works.
    TextStyle v(double n) => display.copyWith(
        fontSize: 40, fontVariations: [FontVariation('wght', n)]);
    double vw(double n) => (TextPainter(
          text: TextSpan(text: 'USE GIVE TOSS', style: v(n)),
          textDirection: TextDirection.ltr,
        )..layout())
            .width;
    expect(vw(900), greaterThan(vw(800)));
  });
}
