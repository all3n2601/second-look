import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/app.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/theme/app_theme.dart' show cameraNavTheme;
import 'package:second_look/theme/tokens.dart';

import '../support/fakes.dart';
import '../support/load_fonts.dart';

Widget _app(CameraGateway camera) => ProviderScope(
  overrides: [
    cameraGatewayProvider.overrideWithValue(camera),
    ruleBookProvider.overrideWith((ref) => loadRuleBook()),
    scanCacheProvider.overrideWithValue(InMemoryScanCache()),
    diversionRepoProvider.overrideWithValue(InMemoryDiversionRepo()),
  ],
  child: const SecondLookApp(),
);

/// Ground colour of the shell's bottom navigation bar as drawn.
Color? _navColor(WidgetTester tester) {
  final material = tester.widget<Material>(
    find
        .descendant(
          of: find.byType(NavigationBar),
          matching: find.byType(Material),
        )
        .first,
  );
  return material.color;
}

Finder _tab(String label) => find.descendant(
  of: find.byType(NavigationBar),
  matching: find.text(label),
);

void main() {
  setUpAll(loadAppFonts);

  testWidgets('nav is dark under the camera and light on the Impact tab',
      (tester) async {
    await tester.pumpWidget(_app(FakeCameraGateway()));
    await tester.pumpAndSettle();
    expect(_navColor(tester), Tokens.camBackground);

    await tester.tap(_tab('Impact'));
    await tester.pumpAndSettle();
    expect(_navColor(tester), Tokens.paper);

    await tester.tap(_tab('Scan'));
    await tester.pumpAndSettle();
    expect(_navColor(tester), Tokens.camBackground);
  });

  testWidgets('nav stays light on the "Camera is off" page', (tester) async {
    await tester.pumpWidget(_app(FakeCameraGateway(initResult: false)));
    await tester.pumpAndSettle();
    expect(find.text('Camera is off'), findsOneWidget);
    expect(_navColor(tester), Tokens.paper);
  });

  test('dark nav theme keeps labels and icons legible (4.5:1)', () {
    final theme = cameraNavTheme();
    expect(theme.backgroundColor, Tokens.camBackground);
    for (final states in [
      <WidgetState>{},
      {WidgetState.selected},
    ]) {
      final label = theme.labelTextStyle!.resolve(states)!.color!;
      final icon = theme.iconTheme!.resolve(states)!.color!;
      expect(_contrast(label, Tokens.camBackground), greaterThanOrEqualTo(4.5),
          reason: 'label $states');
      expect(_contrast(icon, Tokens.camBackground), greaterThanOrEqualTo(4.5),
          reason: 'icon $states');
    }
  });
}

double _lum(Color c) {
  double ch(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double _contrast(Color a, Color b) {
  final la = _lum(a), lb = _lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}
