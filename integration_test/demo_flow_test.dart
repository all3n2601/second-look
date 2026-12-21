// ignore_for_file: avoid_print
// Scripted walk through the real app, paced for a screen recording.
//
// Run it while `xcrun simctl io <udid> recordVideo` is capturing (see
// docs/demo/README.md; tool/record_demo.sh does both). It prints DEMO_READY
// when the first frame is up, `SHOT <name>` at each key screen and DEMO_DONE
// at the end, so a wrapper script can start/stop the recorder and grab stills.
//
// Everything is offline and repeatable: settings use an in-memory
// SharedPreferences, scan history and the impact log are in-memory and seeded,
// the location is a fixed Boston point (no permission dialog), and Supabase is
// not configured (recipes fall back to the offline tips).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:second_look/app.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/data/settings_repo.dart';
import 'package:second_look/features/result/result_args.dart';
import 'package:second_look/features/scan/scan_screen.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/widgets/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FixedLocation implements LocationGateway {
  @override
  Future<LatLng?> current() async => const LatLng(42.3467, -71.0972);
}

/// Global pacing: 1.0 is the slow, read-every-word speed; lower is brisker.
const double kPace = 0.62;

Future<void> hold(WidgetTester tester, double seconds) =>
    tester.pump(Duration(milliseconds: (seconds * kPace * 1000).round()));

/// Prints a marker the recorder script reacts to (it takes a still), then
/// holds the screen still long enough for that still to be taken.
Future<void> shot(WidgetTester tester, String name) async {
  print('SHOT $name');
  await hold(tester, 1.3);
}

/// Opens Result for a scan, like tapping a recent scan or finishing a camera
/// scan. (The camera-off Scan screen has no recent strip, and the simulator has
/// no camera, so the route is pushed directly.)
Future<void> openResult(WidgetTester tester, ScanResult scan) async {
  final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
  unawaited(router.push('/result', extra: ResultArgs(scan: scan)));
  await hold(tester, 3);
}

/// A press with a visible "down" moment (the buttons scale on press).
Future<void> press(WidgetTester tester, Finder finder) async {
  expect(finder, findsOneWidget, reason: 'tap target $finder');
  final g = await tester.startGesture(tester.getCenter(finder));
  await tester.pump(const Duration(milliseconds: 160));
  await g.up();
  await tester.pump(const Duration(milliseconds: 700));
}

/// Types [text] a character at a time.
Future<void> typeSlowly(WidgetTester tester, Finder field, String text) async {
  for (var i = 1; i <= text.length; i++) {
    await tester.enterText(field, text.substring(0, i));
    await tester.pump(const Duration(milliseconds: 170));
  }
  await hold(tester, 1.2);
}

/// Scrolls the page smoothly until [finder] sits comfortably on screen.
Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  final view = tester.view;
  final height = view.physicalSize.height / view.devicePixelRatio;
  for (var i = 0; i < 25; i++) {
    if (finder.evaluate().isNotEmpty) {
      final y = tester.getCenter(finder.first).dy;
      if (y > 150 && y < height - 160) {
        // A drag ends with a fling: wait until the page has stopped moving.
        var last = y;
        for (var k = 0; k < 20; k++) {
          await hold(tester, 0.25);
          final now = tester.getCenter(finder.first).dy;
          if ((now - last).abs() < 0.5) break;
          last = now;
        }
        return;
      }
      if (y < 150) {
        await tester.timedDrag(
          find.byType(Scrollable).first,
          const Offset(0, 260),
          const Duration(milliseconds: 700),
        );
        await hold(tester, 0.3);
        continue;
      }
    }
    await tester.timedDrag(
      find.byType(Scrollable).first,
      const Offset(0, -260),
      const Duration(milliseconds: 700),
    );
    await hold(tester, 0.3);
  }
  fail('could not scroll to $finder');
}

Future<void> back(WidgetTester tester) async {
  await press(tester, find.byIcon(Icons.arrow_back_ios_new_rounded).last);
  await hold(tester, 0.6);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Second Look demo walk-through', (tester) async {
    WidgetsApp.debugAllowBannerOverride = false;
    SharedPreferences.setMockInitialValues({});
    final rules = await RuleBook.load(rootBundle);

    const chair = ScanResult(
      itemName: 'Wooden desk chair',
      kind: ItemKind.object,
      categoryId: 'furniture',
      confidence: 0.93,
      condition: Condition.good,
      daysLeft: null,
      reusable: true,
    );
    const strawberries = ScanResult(
      itemName: 'Strawberries',
      kind: ItemKind.food,
      categoryId: 'produce_fresh',
      confidence: 0.96,
      condition: Condition.good,
      daysLeft: 3,
      reusable: false,
    );

    final diversions = InMemoryDiversionRepo();
    await diversions.log(tier: Tier.use, rule: rules.byId('produce_fresh')!);
    await diversions.log(tier: Tier.use, rule: rules.byId('bread_baked')!);
    await diversions.log(tier: Tier.give, rule: rules.byId('books')!);
    await diversions.log(tier: Tier.give, rule: rules.byId('furniture')!);
    await diversions.log(tier: Tier.toss, rule: rules.byId('battery_lithium')!);
    await diversions.log(tier: Tier.toss, rule: rules.byId('paint_oil')!);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(const AppSettings()),
          rawScanCacheProvider.overrideWithValue(InMemoryScanCache()),
          diversionRepoProvider.overrideWithValue(diversions),
          locationGatewayProvider.overrideWithValue(_FixedLocation()),
        ],
        child: const SecondLookApp(),
      ),
    );
    await hold(tester, 2);
    print('DEMO_READY');

    // 1. Scan screen (no camera on the simulator: the camera-off card).
    await hold(tester, 4);
    await shot(tester, '01-scan');

    // 2. Hazardous: lithium battery -> "Don't put it in the bin" -> Toss.
    await press(tester, find.byKey(ScanScreen.pickFromListKey));
    await hold(tester, 1.5);
    await shot(tester, '02-picker');
    await typeSlowly(
      tester,
      find.byKey(const ValueKey('picker-search')),
      'lithium',
    );
    await shot(tester, '03-picker-search');
    await press(tester, find.textContaining('Lithium and rechargeable'));
    await hold(tester, 3.5);
    expect(find.text("Don't put it in the bin"), findsOneWidget);
    await shot(tester, '04-result-hazard');
    await press(tester, find.byKey(const ValueKey('result-action')));
    await hold(tester, 6);
    await shot(tester, '05-toss-map');
    await tester.timedDrag(
      find.byType(Scrollable).first,
      const Offset(0, -300),
      const Duration(milliseconds: 900),
    );
    await hold(tester, 2.5);
    await back(tester); // Toss -> Result
    await hold(tester, 1);
    await back(tester); // Result -> Scan
    await hold(tester, 1.5);

    // 3. Food with days left: Strawberries -> Use it -> recipes.
    await openResult(tester, strawberries);
    await shot(tester, '06-result-food');
    await press(tester, find.byKey(const ValueKey('result-action')));
    await hold(tester, 7);
    await shot(tester, '07-use-recipes');
    await tester.timedDrag(
      find.byType(Scrollable).first,
      const Offset(0, -260),
      const Duration(milliseconds: 800),
    );
    await hold(tester, 2.5);
    await back(tester); // Use -> Result
    await hold(tester, 0.8);
    await back(tester); // Result -> Scan
    await hold(tester, 1.2);

    // 4. A reusable object: the chair -> Give.
    await openResult(tester, chair);
    await shot(tester, '08-result-object');
    await press(tester, find.text('Give it'));
    await hold(tester, 6);
    await shot(tester, '09-give');
    await tester.timedDrag(
      find.byType(Scrollable).first,
      const Offset(0, -260),
      const Duration(milliseconds: 800),
    );
    await hold(tester, 2.5);
    await back(tester); // Give -> Result
    await hold(tester, 0.8);
    await back(tester); // Result -> Scan
    await hold(tester, 1.2);

    // 5. My impact.
    await press(tester, find.byKey(AppShell.impactTabKey));
    await hold(tester, 4);
    await shot(tester, '10-impact');
    await tester.timedDrag(
      find.byType(Scrollable).first,
      const Offset(0, -260),
      const Duration(milliseconds: 800),
    );
    await hold(tester, 2);

    // 6. Settings: units, radius, text size, a destructive confirm.
    await tester.timedDrag(
      find.byType(Scrollable).first,
      const Offset(0, 600),
      const Duration(milliseconds: 800),
    );
    await hold(tester, 0.6);
    await press(tester, find.byKey(PebbleGearButton.buttonKey));
    await hold(tester, 2.5);
    await shot(tester, '11-settings');
    await scrollTo(tester, find.text('Metric'));
    await press(tester, find.text('Metric'));
    await hold(tester, 2);
    await shot(tester, '12-settings-metric');
    await scrollTo(tester, find.text('25 km'));
    await press(tester, find.text('25 km'));
    await hold(tester, 2);
    await scrollTo(tester, find.text('Large'));
    await press(tester, find.text('Large'));
    await hold(tester, 2.5);
    await shot(tester, '13-settings-large-text');
    await press(tester, find.text('Normal'));
    await hold(tester, 1.2);
    await scrollTo(tester, find.text('Reset my impact'));
    await press(tester, find.text('Reset my impact'));
    await hold(tester, 3);
    await shot(tester, '14-confirm-sheet');
    await press(tester, find.text('Keep it'));
    await hold(tester, 1.5);
    await tester.timedDrag(
      find.byType(Scrollable).first,
      const Offset(0, 3000),
      const Duration(milliseconds: 900),
    );
    await hold(tester, 1);
    await back(tester); // Settings -> Impact

    // 7. Back to Scan.
    await hold(tester, 1);
    await press(tester, find.byKey(AppShell.scanTabKey));
    await hold(tester, 4);
    await shot(tester, '15-scan-end');
    print('DEMO_DONE');
  }, timeout: const Timeout(Duration(minutes: 10)));
}
