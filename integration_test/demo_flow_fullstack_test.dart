// ignore_for_file: avoid_print
// FULL-STACK demo: real local Supabase (auth, listings, storage, edge functions)
// plus a stand-in model server. The camera is faked with real JPEGs so the real
// downscale -> identify pipeline runs. See docs/demo/record_demo_fullstack.sh.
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
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:second_look/app.dart';
import 'package:second_look/bootstrap.dart';
import 'package:second_look/data/photo_picker.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/features/auth/login_screen.dart';
import 'package:second_look/features/settings/settings_sections.dart';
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

const _dir = String.fromEnvironment('FIXTURE_DIR');
Uint8List _photo(String n) => File('$_dir/$n.jpg').readAsBytesSync();

/// Camera seam fake: a static frame as the preview, real JPEG bytes on capture.
class FakeCamera implements CameraGateway {
  static Uint8List current = _photo('batteries');
  @override
  Future<bool> init() async => true;
  @override
  Widget preview() => Image.memory(current, fit: BoxFit.cover, gaplessPlayback: true);
  @override
  Future<Uint8List> capture() async => current;
  @override
  void dispose() {}
}

class FakePicker implements PhotoPicker {
  @override
  Future<Uint8List?> pick({PhotoSource source = PhotoSource.camera}) async => _photo('chair-wood');
}

/// Steers the stand-in model server for the next scan.
Future<void> standIn(WidgetTester tester, Map<String, Object?> answer) =>
    tester.runAsync(() async {
      final c = HttpClient();
      final r = await c.postUrl(Uri.parse('http://127.0.0.1:8787/demo/next'));
      r.write(jsonEncode(answer));
      await (await r.close()).drain<void>();
      c.close();
    }) as Future<void>;

/// Pumps (real time) until [f] is on screen.
Future<void> waitFor(WidgetTester tester, Finder f, [int seconds = 45]) async {
  for (var i = 0; i < seconds * 4; i++) {
    if (f.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 250));
  }
  print('VISIBLE: ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).toList()}');
  fail('timed out waiting for $f');
}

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

  testWidgets('Second Look full-stack demo', (tester) async {
    WidgetsApp.debugAllowBannerOverride = false;
    tester.testTextInput.register(); // keep iOS autofill / Save Password sheets out of the recording
    HttpOverrides.global = null; // real network, not the test binding's mock
    SharedPreferences.setMockInitialValues({});
    // Same initialisation as lib/main.dart.
    final started = await initSupabaseSafely(
      const String.fromEnvironment('SUPABASE_URL'),
      const String.fromEnvironment('SUPABASE_ANON_KEY'),
    );
    expect(started, isTrue, reason: 'Supabase must start against the local stack');
    final rules = await RuleBook.load(rootBundle);
    expect(rules.byId('battery_lithium'), isNotNull);

    const chair = ScanResult(
      itemName: 'Wooden desk chair',
      kind: ItemKind.object,
      categoryId: 'furniture',
      confidence: 0.93,
      condition: Condition.good,
      daysLeft: null,
      reusable: true,
    );
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final email = 'demo+$stamp@example.com';

    try {
      final r = await tester.runAsync(() => Supabase.instance.client.auth.signUp(email: 'probe+$stamp@example.com', password: 'demo-password-1'));
      print('PROBE ${r?.user?.email}');
      await tester.runAsync(() => Supabase.instance.client.auth.signOut());
    } catch (e) {
      print('PROBE ERR $e');
    }
    print('DEMO_READY');
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 4)));
    print('APP_START');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(const AppSettings()),
          initialEntryChosenProvider.overrideWithValue(false),
          initialRouteProvider.overrideWithValue('/splash'),
          rawScanCacheProvider.overrideWithValue(InMemoryScanCache()),
          diversionRepoProvider.overrideWithValue(InMemoryDiversionRepo()),
          locationGatewayProvider.overrideWithValue(_FixedLocation()),
          cameraGatewayProvider.overrideWithValue(FakeCamera()),
          photoPickerProvider.overrideWithValue(FakePicker()),
        ],
        child: const SecondLookApp(),
      ),
    );

    // 1. Splash, then create a real account on the local backend.
    cap(0);
    await hold(tester, 6.4);
    await press(tester, find.text('Create account'));
    await hold(tester, 1);
    await tester.tap(find.byKey(LoginScreen.emailKey));
    await typeSlowly(tester, find.byKey(LoginScreen.emailKey), email);
    await typeSlowly(tester, find.byKey(LoginScreen.passwordKey), 'demo-password-1');
    await scrollTo(tester, find.byKey(LoginScreen.submitKey));
    print('SUBMIT at ${tester.getCenter(find.byKey(LoginScreen.submitKey))} view ${tester.view.physicalSize / tester.view.devicePixelRatio}');
    await tester.tap(find.byKey(LoginScreen.passwordKey));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await hold(tester, 2);
    print('AFTER: ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).toList()}');
    await waitFor(tester, find.byKey(AppShell.scanTabKey));
    await hold(tester, 3);
    capEnd();

    // 2. Batteries: real pipeline, real model answer (alkaline = trash is fine).
    cap(1);
    FakeCamera.current = _photo('batteries');
    await hold(tester, 3);
    await press(tester, find.byKey(ScanScreen.shutterKey));
    await hold(tester, 2);
    await waitFor(tester, find.byKey(const ValueKey('result-headline')), 60);
    await hold(tester, 5);
    capEnd();
    await toScan(tester);
    await hold(tester, 1);

    // 3. Old phone: electronics drop-off, then log it.
    cap(2);
    FakeCamera.current = _photo('old-phone');
    await hold(tester, 2);
    await press(tester, find.byKey(ScanScreen.shutterKey));
    await waitFor(tester, find.byKey(const ValueKey('result-action')), 60);
    await hold(tester, 4);
    await press(tester, find.byKey(const ValueKey('result-action')));
    await hold(tester, 7);
    await drag(tester, -320, 3);
    await drag(tester, 320, 1.5);
    await press(tester, find.text('I dropped it off'));
    await hold(tester, 2);
    await toScan(tester);
    await hold(tester, 1);
    capEnd();

    // 4. Strawberries: Use screen with recipes from the recipes function.
    cap(3);
    FakeCamera.current = _photo('strawberries');
    await hold(tester, 2);
    await press(tester, find.byKey(ScanScreen.shutterKey));
    await waitFor(tester, find.byKey(const ValueKey('result-action')));
    await hold(tester, 4);
    await press(tester, find.byKey(const ValueKey('result-action')));
    await hold(tester, 7);
    final header = find.byKey(const ValueKey('recipe-header-0'));
    if (header.evaluate().isNotEmpty) {
      await press(tester, header);
      await hold(tester, 3.5);
    }
    await drag(tester, -300, 2.5);
    await press(tester, find.text('I used it'));
    await hold(tester, 2.5);
    await toScan(tester);
    await hold(tester, 1);
    capEnd();

    // 5. Chair: Give screen with real seeded listings, claim one.
    cap(5);
    FakeCamera.current = _photo('led-bulb');
    await hold(tester, 2);
    await press(tester, find.byKey(ScanScreen.shutterKey));
    await waitFor(tester, find.text('Give it'));
    await hold(tester, 3);
    await press(tester, find.text('Give it'));
    await waitFor(tester, find.text('Claim'), 30);
    await hold(tester, 4);
    await drag(tester, -300, 2.5);
    await drag(tester, 300, 1);
    await press(tester, find.text('Claim').first);
    await waitFor(tester, find.text('Claimed'), 20);
    await hold(tester, 4);
    await press(tester, find.text('Done'));
    await hold(tester, 2);
    capEnd();

    // 6. List yours: title, photo through the fake picker, real insert + upload.
    cap(6);
    await toScan(tester);
    FakeCamera.current = _photo('chair-wood');
    await hold(tester, 2);
    await press(tester, find.byKey(ScanScreen.shutterKey));
    await waitFor(tester, find.text('Give it'), 60);
    await hold(tester, 3);
    await press(tester, find.text('Give it'));
    await hold(tester, 5);
    await press(tester, find.text('List yours'));
    await hold(tester, 3);
    await typeSlowly(tester, find.byType(TextField).first, 'Oak desk chair, sturdy');
    await press(tester, find.text('Add a photo (optional)'));
    await hold(tester, 1.5);
    await press(tester, find.text('Choose from library'));
    await hold(tester, 3);
    await press(tester, find.text('List item'));
    await waitFor(tester, find.byKey(AppShell.scanTabKey), 30);
    await hold(tester, 3);
    await openResult(tester, chair);
    await press(tester, find.text('Give it'));
    await waitFor(tester, find.byKey(const ValueKey('listing-x')).hitTestable().evaluate().isEmpty ? find.textContaining('Oak desk') : find.textContaining('Oak desk'), 30);
    await hold(tester, 5);
    capEnd();
    await toScan(tester);

    // 7. My impact.
    cap(7);
    await press(tester, find.byKey(AppShell.impactTabKey));
    await hold(tester, 6);
    await drag(tester, -300, 3);
    await drag(tester, 600, 1);
    capEnd();

    // 8. Settings: account email, units, radius, text size, privacy.
    cap(8);
    await press(tester, find.byKey(PebbleGearButton.buttonKey));
    await hold(tester, 4);
    expect(find.text(email), findsWidgets);
    await scrollTo(tester, find.text('Metric'));
    await press(tester, find.text('Metric'));
    await hold(tester, 3);
    await scrollTo(tester, find.text('Search radius'));
    await hold(tester, 3);
    await scrollTo(tester, find.text('Large'));
    await press(tester, find.text('Large'));
    await hold(tester, 3);
    await press(tester, find.text('Normal'));
    await hold(tester, 1.5);
    await scrollTo(tester, find.text('What leaves your phone'));
    await hold(tester, 4);
    capEnd();

    // 9. AI off -> Scan shows the AI-off card -> back on; sign-out cancelled.
    cap(9);
    final aiSwitch = find.descendant(
      of: find.ancestor(of: find.text('Identify items with AI'), matching: find.byType(PebbleSwitchTile)),
      matching: find.byType(Switch),
    );
    await scrollTo(tester, find.text('Identify items with AI'));
    await hold(tester, 1.5);
    await press(tester, aiSwitch);
    await hold(tester, 3);
    await back(tester);
    await press(tester, find.byKey(AppShell.scanTabKey));
    await waitFor(tester, find.byKey(ScanScreen.aiOffKey), 10);
    await hold(tester, 4);
    await press(tester, find.byKey(ScanScreen.aiOffSettingsKey));
    await hold(tester, 2);
    await scrollTo(tester, find.text('Identify items with AI'));
    await press(tester, aiSwitch);
    await hold(tester, 3);
    await drag(tester, -4000, 1);
    await scrollTo(tester, find.byKey(AccountSection.signOutKey));
    await press(tester, find.byKey(AccountSection.signOutKey));
    await hold(tester, 3);
    await press(tester, find.text('Stay signed in'));
    await hold(tester, 2);
    capEnd();

    // 10. End on Scan.
    cap(10);
    await back(tester);
    await press(tester, find.byKey(AppShell.scanTabKey));
    await hold(tester, 5);
    capEnd();
    print('DEMO_DONE');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
