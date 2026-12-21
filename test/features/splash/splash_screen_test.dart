import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/features/splash/splash_screen.dart';
import 'package:second_look/theme/app_theme.dart';

import '../../support/load_fonts.dart';

Widget _host({
  required VoidCallback onFinished,
  bool reduced = false,
  double textScale = 1,
}) {
  return MaterialApp(
    theme: buildTheme(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: reduced,
        textScaler: TextScaler.linear(textScale),
      ),
      child: child!,
    ),
    home: SplashScreen(onFinished: onFinished),
  );
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('shows the brand and finishes exactly once after ~1.6 s', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(_host(onFinished: () => calls++));
    expect(find.text('Second Look'), findsOneWidget);
    expect(find.text('Use it. Give it. Toss it right.'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1500));
    expect(calls, 0);
    await tester.pump(const Duration(milliseconds: 150));
    expect(calls, 1);
    await tester.pump(const Duration(seconds: 3));
    expect(calls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tap skips immediately and does not finish twice', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(_host(onFinished: () => calls++));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(SplashScreen.tapKey));
    expect(calls, 1);
    await tester.tap(find.byKey(SplashScreen.tapKey));
    await tester.pump(const Duration(seconds: 3));
    expect(calls, 1);
  });

  testWidgets('reduced motion shows the final frame then finishes at 400 ms', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(_host(onFinished: () => calls++, reduced: true));
    // Final frame is already fully opaque.
    final opacities = tester
        .widgetList<Opacity>(find.byType(Opacity))
        .map((o) => o.opacity);
    expect(opacities.where((o) => o == 1.0).length, greaterThanOrEqualTo(3));
    expect(find.text('Second Look'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 350));
    expect(calls, 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(calls, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(calls, 1);
  });

  testWidgets('never calls onFinished after dispose', (tester) async {
    var calls = 0;
    await tester.pumpWidget(_host(onFinished: () => calls++));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    expect(calls, 0);

    await tester.pumpWidget(_host(onFinished: () => calls++, reduced: true));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    expect(calls, 0);
  });

  testWidgets('exposes a single semantic label', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(onFinished: () {}));
    expect(
      find.bySemanticsLabel(RegExp('Second Look. Use it. Give it')),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 2));
    handle.dispose();
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'no overflow at 320x568 with text scale 1.3 (reduced=$reduced)',
      (tester) async {
        tester.view.physicalSize = const Size(320 * 2, 568 * 2);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          _host(onFinished: () {}, textScale: 1.3, reduced: reduced),
        );
        for (var i = 0; i < 18; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
        }
      },
    );
  }
}
