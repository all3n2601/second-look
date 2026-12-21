import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/app.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/data/settings_repo.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/features/settings/settings_screen.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/widgets/pebble_tab_bar.dart';

import '../support/fakes.dart';
import '../support/load_fonts.dart';

Widget _app(CameraGateway camera, {AppSettings? settings}) => ProviderScope(
  overrides: [
    cameraGatewayProvider.overrideWithValue(camera),
    ruleBookProvider.overrideWith((ref) => loadRuleBook()),
    scanCacheProvider.overrideWithValue(InMemoryScanCache()),
    diversionRepoProvider.overrideWithValue(InMemoryDiversionRepo()),
    ?(settings == null
        ? null
        : initialSettingsProvider.overrideWithValue(settings)),
  ],
  child: const SecondLookApp(),
);

Finder _tab(String label) => find.descendant(
  of: find.byType(PebbleFloatingTabBar),
  matching: find.text(label),
);

void main() {
  setUpAll(loadAppFonts);

  testWidgets('floating tab bar shows Scan and My impact, no NavigationBar', (
    tester,
  ) async {
    await tester.pumpWidget(_app(FakeCameraGateway()));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    expect(_tab('Scan'), findsOneWidget);
    expect(_tab('My impact'), findsOneWidget);
  });

  testWidgets('tapping a tab switches branches and back', (tester) async {
    await tester.pumpWidget(_app(FakeCameraGateway()));
    await tester.pumpAndSettle();
    PebbleFloatingTabBar bar() =>
        tester.widget<PebbleFloatingTabBar>(find.byType(PebbleFloatingTabBar));
    expect(bar().currentIndex, 0);

    await tester.tap(_tab('My impact'));
    await tester.pumpAndSettle();
    expect(bar().currentIndex, 1);

    await tester.tap(_tab('Scan'));
    await tester.pumpAndSettle();
    expect(bar().currentIndex, 0);
  });

  testWidgets('tab bar stays on the "Camera is off" page too', (tester) async {
    await tester.pumpWidget(_app(FakeCameraGateway(initResult: false)));
    await tester.pumpAndSettle();
    expect(find.text('Camera is off'), findsOneWidget);
    expect(find.byType(PebbleFloatingTabBar), findsOneWidget);
  });

  testWidgets('tab bar height is added to the branch screen bottom padding', (
    tester,
  ) async {
    await tester.pumpWidget(_app(FakeCameraGateway()));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(AppShell));
    final shellBottom = MediaQuery.paddingOf(context).bottom;
    final inner = tester.element(find.byType(Scaffold).at(1));
    expect(
      MediaQuery.paddingOf(inner).bottom,
      shellBottom + PebbleFloatingTabBar.clearance,
    );
  });

  testWidgets('/settings opens a full-screen page without the tab bar', (
    tester,
  ) async {
    await tester.pumpWidget(_app(FakeCameraGateway()));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppShell)),
    );
    container.read(routerProvider).push('/settings');
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Settings'), findsWidgets);
    expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsOneWidget);
    expect(find.byType(PebbleFloatingTabBar).hitTestable(), findsNothing);
  });

  group('accessibility settings', () {
    final base = MediaQueryData(
      textScaler: const TextScaler.linear(1.1),
      disableAnimations: false,
    );

    test('text scale multiplies the system scale', () {
      double scale(TextScaleChoice c) => applyAccessibilitySettings(
        base,
        AppSettings(textScale: c),
      ).textScaler.scale(10);
      expect(scale(TextScaleChoice.normal), closeTo(11, 1e-9));
      expect(scale(TextScaleChoice.small), closeTo(11 * 0.9, 1e-9));
      expect(scale(TextScaleChoice.large), closeTo(11 * 1.2, 1e-9));
    });

    test('reduce motion system / on / off', () {
      bool dis(MediaQueryData d, ReduceMotion m) => applyAccessibilitySettings(
        d,
        AppSettings(reduceMotion: m),
      ).disableAnimations;
      expect(dis(base, ReduceMotion.system), isFalse);
      expect(
        dis(base.copyWith(disableAnimations: true), ReduceMotion.system),
        isTrue,
      );
      expect(dis(base, ReduceMotion.on), isTrue);
      expect(
        dis(base.copyWith(disableAnimations: true), ReduceMotion.off),
        isFalse,
      );
    });

    testWidgets('settings reach the app subtree through MediaQuery', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          FakeCameraGateway(),
          settings: const AppSettings(
            textScale: TextScaleChoice.large,
            reduceMotion: ReduceMotion.on,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(AppShell));
      expect(MediaQuery.textScalerOf(context).scale(10), closeTo(12, 1e-9));
      expect(MediaQuery.disableAnimationsOf(context), isTrue);
    });
  });
}
