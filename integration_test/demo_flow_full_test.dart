// ignore_for_file: avoid_print
// Full-length (about 2.5 min) scripted walk through the real app, starting at
// the splash like production, paced for a screen recording. Prints CAP <n> /
// CAP_END markers that docs/demo/record_demo_full.sh timestamps for captions.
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
const double kPace = 1.0;

Future<void> hold(WidgetTester tester, double seconds) =>
    tester.pump(Duration(milliseconds: (seconds * kPace * 1000).round()));

/// Prints a marker the recorder script reacts to (it takes a still), then
/// holds the screen still long enough for that still to be taken.
Future<void> shot(WidgetTester tester, String name) async {
  await hold(tester, 0.3);
}

void cap(int n) => print('CAP $n');
void capEnd() => print('CAP_END');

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


Future<void> drag(WidgetTester tester, double dy, [double after = 2.5]) async {
  await tester.timedDrag(
    find.byType(Scrollable).first,
    Offset(0, dy),
    const Duration(milliseconds: 900),
  );
  await hold(tester, after);
}

Future<void> toScan(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    if (find.byKey(AppShell.scanTabKey).evaluate().isNotEmpty) return;
    await back(tester);
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Second Look full demo walk-through', (tester) async {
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
    expect(rules.byId('battery_lithium'), isNotNull);

    final diversions = InMemoryDiversionRepo(); // starts empty
    print('DEMO_READY');
    // Real-time wait so the recorder is running before the first frame.
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 4)));
    print('APP_START');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(const AppSettings()),
          initialEntryChosenProvider.overrideWithValue(false),
          initialRouteProvider.overrideWithValue('/splash'),
          rawScanCacheProvider.overrideWithValue(InMemoryScanCache()),
          diversionRepoProvider.overrideWithValue(diversions),
          locationGatewayProvider.overrideWithValue(_FixedLocation()),
        ],
        child: const SecondLookApp(),
      ),
    );

    // 1. Splash plays fully, then the login screen.
    cap(0);
    await hold(tester, 2.4);
    await hold(tester, 4);
    expect(find.text('Continue as guest'), findsOneWidget);
    await press(tester, find.text('Continue as guest'));
    await hold(tester, 1.5);
    capEnd();

    // 2. Scan (camera-off card) -> picker -> lithium battery.
    cap(1);
    await hold(tester, 4);
    await press(tester, find.byKey(ScanScreen.pickFromListKey));
    await hold(tester, 2);
    await typeSlowly(tester, find.byKey(const ValueKey('picker-search')), 'battery');
    await hold(tester, 1);
    capEnd();

    // 3. Hazard: Result -> Toss map -> Also nearby -> I dropped it off.
    await press(tester, find.textContaining('Lithium and rechargeable'));
    cap(2);
    await hold(tester, 4);
    expect(find.text("Don't put it in the bin"), findsOneWidget);
    await press(tester, find.byKey(const ValueKey('result-action')));
    await hold(tester, 6);
    await drag(tester, -320, 3);
    await drag(tester, 320, 1.5);
    await press(tester, find.text('I dropped it off'));
    await hold(tester, 3);
    await toScan(tester);
    await hold(tester, 1.5);
    capEnd();

    // 4. Food: Use screen, expand a recipe, log "I used it".
    cap(3);
    await openResult(tester, strawberries);
    await hold(tester, 3);
    await press(tester, find.byKey(const ValueKey('result-action')));
    await hold(tester, 7);
    final header = find.byKey(const ValueKey('recipe-header-0'));
    if (header.evaluate().isNotEmpty) {
      await press(tester, header);
      await hold(tester, 3.5);
    }
    await drag(tester, -300, 2.5);
    await press(tester, find.text('I used it'));
    await hold(tester, 3);
    await toScan(tester);
    await hold(tester, 1);
    capEnd();

    // 5. Reusable: Give screen, open the "List yours" form.
    cap(4);
    await openResult(tester, chair);
    await hold(tester, 3);
    await press(tester, find.text('Give it'));
    await hold(tester, 6);
    await press(tester, find.text('List yours'));
    await hold(tester, 4);
    await drag(tester, -300, 2.5);
    await toScan(tester);
    await hold(tester, 1);
    capEnd();

    // 6. My impact with the two real logged items.
    cap(5);
    await press(tester, find.byKey(AppShell.impactTabKey));
    await hold(tester, 6);
    await drag(tester, -300, 3);
    await drag(tester, 600, 1);
    capEnd();

    // 7. Settings tour.
    cap(6);
    await press(tester, find.byKey(PebbleGearButton.buttonKey));
    await hold(tester, 3.5);
    await scrollTo(tester, find.text('Identify items with AI'));
    await hold(tester, 3);
    await scrollTo(tester, find.text('Use my location'));
    await hold(tester, 3);
    await scrollTo(tester, find.text('Metric'));
    await hold(tester, 1.5);
    await press(tester, find.text('Metric'));
    await hold(tester, 3);
    await scrollTo(tester, find.text('Large'));
    await press(tester, find.text('Large'));
    await hold(tester, 3);
    await press(tester, find.text('Normal'));
    await hold(tester, 1.5);
    await scrollTo(tester, find.text('Show demo listings'));
    await hold(tester, 3);
    await scrollTo(tester, find.text('What leaves your phone'));
    await hold(tester, 4);
    await scrollTo(tester, find.text('Reset my impact'));
    await press(tester, find.text('Reset my impact'));
    await hold(tester, 3);
    await press(tester, find.text('Keep it'));
    await hold(tester, 1.5);
    await drag(tester, -1500, 1);
    await press(tester, find.text('About Second Look'));
    await hold(tester, 4);
    await tester.tapAt(const Offset(200, 70));
    await hold(tester, 1.5);
    await tester.timedDrag(
      find.byType(Scrollable).first,
      const Offset(0, 4000),
      const Duration(milliseconds: 900),
    );
    await hold(tester, 1);
    await back(tester);
    capEnd();

    // 8. Back to Scan.
    cap(7);
    await hold(tester, 1);
    await press(tester, find.byKey(AppShell.scanTabKey));
    await hold(tester, 5);
    capEnd();
    print('DEMO_DONE');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
