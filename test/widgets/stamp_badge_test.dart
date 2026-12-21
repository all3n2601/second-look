import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/theme/tokens.dart';
import 'package:second_look/widgets/stamp_badge.dart';

Widget _host(Widget child, {bool disableAnimations = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: disableAnimations),
    child: Scaffold(body: Center(child: child)),
  ),
);

double _scale(WidgetTester tester) {
  final t = tester.widget<Transform>(
    find.descendant(
      of: find.byType(StampBadge),
      matching: find.byKey(StampBadge.scaleKey),
    ),
  );
  return t.transform.getMaxScaleOnAxis();
}

void main() {
  testWidgets('StampBadge shows USE, GIVE, TOSS labels', (tester) async {
    for (final entry in {
      Tier.use: 'USE',
      Tier.give: 'GIVE',
      Tier.toss: 'TOSS',
    }.entries) {
      await tester.pumpWidget(
        _host(StampBadge(tier: entry.key, animate: false)),
      );
      expect(find.text(entry.value), findsOneWidget);
    }
  });

  testWidgets('StampBadge uses display font weight 900', (tester) async {
    await tester.pumpWidget(
      _host(const StampBadge(tier: Tier.use, animate: false)),
    );
    final text = tester.widget<Text>(find.text('USE'));
    expect(text.style?.fontFamily, Tokens.displayFont);
    expect(text.style?.fontWeight, FontWeight.w900);
  });

  testWidgets('StampBadge at rest is rotated about -3 degrees', (tester) async {
    await tester.pumpWidget(
      _host(const StampBadge(tier: Tier.give, animate: false)),
    );
    final t = tester.widget<Transform>(
      find.descendant(
        of: find.byType(StampBadge),
        matching: find.byKey(StampBadge.rotateKey),
      ),
    );
    // Rotation about z: m[0] = cos(a), m[1] = sin(a).
    final m = t.transform.storage;
    final angle = math.atan2(m[1], m[0]);
    expect(angle, closeTo(-0.0524, 0.001));
  });

  testWidgets(
    'StampBadge renders at full scale immediately when animations are disabled',
    (tester) async {
      await tester.pumpWidget(
        _host(const StampBadge(tier: Tier.use), disableAnimations: true),
      );
      expect(_scale(tester), closeTo(1.0, 1e-6));
      expect(tester.hasRunningAnimations, isFalse);
    },
  );

  testWidgets('StampBadge scales down to 1.0 after 300 ms when animated', (
    tester,
  ) async {
    await tester.pumpWidget(_host(const StampBadge(tier: Tier.toss)));
    expect(_scale(tester), closeTo(1.9, 0.01));
    await tester.pump(const Duration(milliseconds: 150));
    final mid = _scale(tester);
    expect(mid, lessThan(1.9));
    expect(mid, greaterThan(1.0));
    await tester.pump(const Duration(milliseconds: 150));
    expect(_scale(tester), closeTo(1.0, 1e-6));
  });

  testWidgets('tapping replays the stamp animation', (tester) async {
    await tester.pumpWidget(_host(const StampBadge(tier: Tier.use)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_scale(tester), closeTo(1.0, 1e-6));
    await tester.tap(find.byType(StampBadge));
    await tester.pump();
    expect(_scale(tester), closeTo(1.9, 0.01));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_scale(tester), closeTo(1.0, 1e-6));
  });

  testWidgets('small size renders a smaller badge than large', (tester) async {
    await tester.pumpWidget(
      _host(
        const StampBadge(tier: Tier.use, size: StampSize.small, animate: false),
      ),
    );
    final small = tester.getSize(find.byType(StampBadge));
    await tester.pumpWidget(
      _host(const StampBadge(tier: Tier.use, animate: false)),
    );
    final large = tester.getSize(find.byType(StampBadge));
    expect(small.width, lessThan(large.width));
  });
}
