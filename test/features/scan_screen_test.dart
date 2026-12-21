import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart' as http_test;
import 'package:second_look/app.dart';
import 'package:go_router/go_router.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/data/scan_api.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/data/settings_repo.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/features/result/category_picker.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/features/scan/scan_screen.dart';
import 'package:second_look/features/settings/settings_screen.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/theme/tokens.dart';
import 'package:second_look/widgets/pebble_button.dart';
import 'package:second_look/widgets/brand_mark.dart';
import 'package:second_look/widgets/pebble_card.dart';

import '../support/fakes.dart';
import '../support/load_fonts.dart';

Widget _app({
  required CameraGateway camera,
  FakeScanApi? api,
  ScanCache? cache,
  AppSettings? settings,
}) {
  final rules = loadRuleBook();
  return ProviderScope(
    overrides: [
      if (settings != null) initialSettingsProvider.overrideWithValue(settings),
      cameraGatewayProvider.overrideWithValue(camera),
      ruleBookProvider.overrideWith((ref) => rules),
      scanCacheProvider.overrideWithValue(cache ?? InMemoryScanCache()),
      diversionRepoProvider.overrideWithValue(InMemoryDiversionRepo()),
      if (api != null) scanApiProvider.overrideWith((ref) async => api),
    ],
    child: const SecondLookApp(),
  );
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets(
    'camera permission denied shows manual picker entry, not a crash',
    (tester) async {
      await tester.pumpWidget(
        _app(camera: FakeCameraGateway(initResult: false)),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Camera is off'), findsOneWidget);
      expect(find.text('Open Settings'), findsOneWidget);
      expect(find.text('Not sure? Pick from a list'), findsOneWidget);
      expect(find.byKey(ScanScreen.shutterKey), findsNothing);
      expect(find.byKey(PebbleGearButton.buttonKey), findsOneWidget);
      expect(find.byKey(ScanScreen.brandKey), findsOneWidget);
      expect(find.text('What are you about to throw out?'), findsOneWidget);

      await tester.tap(find.text('Not sure? Pick from a list'));
      await tester.pumpAndSettle();
      // Result screen with no scan: the picker.
      expect(find.byKey(const ValueKey('result-no-scan')), findsOneWidget);
    },
  );

  testWidgets('tapping shutter shows progress then navigates to result', (
    tester,
  ) async {
    final camera = FakeCameraGateway();
    final api = FakeScanApi();
    await tester.pumpWidget(_app(camera: camera, api: api));
    await tester.pumpAndSettle();

    expect(find.text('What are you about to throw out?'), findsOneWidget);
    expect(find.byKey(ScanScreen.brandKey), findsOneWidget);
    expect(find.text('Second Look'), findsOneWidget);
    expect(find.byType(BrandMark), findsOneWidget);
    expect(tester.getSize(find.byType(BrandMark)), const Size(36, 36));
    expect(
      find.text("Point at it. We'll tell you the best thing to do."),
      findsOneWidget,
    );
    expect(find.text('Not sure? Pick from a list'), findsOneWidget);
    expect(find.byKey(PebbleGearButton.buttonKey), findsOneWidget);
    await tester.tap(find.byKey(ScanScreen.shutterKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(camera.captures, 1);
    expect(api.calls, 1);
    expect(find.text('Taking a look…'), findsOneWidget);
    expect(
      find.text('This can take a few seconds. Times out after 8.'),
      findsOneWidget,
    );
    expect(find.byKey(ScanScreen.progressKey), findsOneWidget);

    // Shutter is disabled while identifying: a second tap does nothing.
    await tester.tap(find.byKey(ScanScreen.shutterKey), warnIfMissed: false);
    await tester.pump();
    expect(camera.captures, 1);

    api.completer.complete(const ScanOutcome.success(batteryScan));
    await tester.pumpAndSettle();

    expect(find.text('Lithium-ion battery'), findsOneWidget);
    expect(find.text("We're pretty sure"), findsOneWidget);
  });

  testWidgets('failed identify navigates to result with the failure message', (
    tester,
  ) async {
    final api = FakeScanApi();
    await tester.pumpWidget(_app(camera: FakeCameraGateway(), api: api));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(ScanScreen.shutterKey));
    await tester.pump();
    api.completer.complete(const ScanOutcome.failed(ScanFailure.offline));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('result-no-scan')), findsOneWidget);
    expect(find.textContaining("Can't reach the scanner"), findsWidgets);
  });

  testWidgets(
    'recent strip shows cached scans and tapping reopens the result',
    (tester) async {
      final cache = InMemoryScanCache();
      await cache.put('a', batteryScan);
      await cache.put('b', bananaScan);
      await tester.pumpWidget(_app(camera: FakeCameraGateway(), cache: cache));
      await tester.pumpAndSettle();

      expect(find.text('Recent'), findsOneWidget);
      expect(find.byKey(const ValueKey('recent-tile-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('recent-tile-1')), findsOneWidget);

      // Newest first: tile 1 is the battery.
      await tester.tap(find.byKey(const ValueKey('recent-tile-1')));
      await tester.pumpAndSettle();
      expect(find.text('Lithium-ion battery'), findsOneWidget);
    },
  );

  testWidgets('history strip tile color follows the first recommended tier, '
      'and tapping a food tile reopens its USE result', (tester) async {
    final cache = InMemoryScanCache();
    await cache.put('a', batteryScan);
    await cache.put('b', bananaScan);
    await tester.pumpWidget(_app(camera: FakeCameraGateway(), cache: cache));
    await tester.pumpAndSettle();

    Color barOf(String key) {
      final box = tester.widget<Container>(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byKey(ValueKey(key.replaceFirst('tile', 'tier'))),
        ),
      );
      return (box.decoration as BoxDecoration).color!;
    }

    expect(barOf('recent-tile-0'), Tokens.use, reason: 'bananas: use first');
    expect(barOf('recent-tile-1'), Tokens.toss, reason: 'battery: toss only');

    await tester.tap(find.byKey(const ValueKey('recent-tile-0')));
    await tester.pumpAndSettle();
    expect(find.text('Bananas'), findsOneWidget);
    final block = tester.widget<PebbleCard>(
      find.descendant(
        of: find.byKey(const ValueKey('result-block')),
        matching: find.byType(PebbleCard),
      ),
    );
    expect(block.color, Tokens.tierColor(Tier.use));
  });

  testWidgets('history strip shows only the last 10 scans, newest first, and '
      'nothing when empty', (tester) async {
    await tester.pumpWidget(_app(camera: FakeCameraGateway()));
    await tester.pumpAndSettle();
    expect(find.text('Recent'), findsNothing);

    final cache = InMemoryScanCache();
    for (var i = 0; i < 12; i++) {
      await cache.put('h$i', i.isEven ? batteryScan : bananaScan);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(camera: FakeCameraGateway(), cache: cache));
    await tester.pumpAndSettle();
    expect(find.text('Recent'), findsOneWidget);
    // Strip is a lazy horizontal list: the first tile is the newest (i = 11,
    // bananas).
    expect(find.byKey(const ValueKey('recent-tile-0')), findsOneWidget);
    final strip = tester.widget<ListView>(
      find.descendant(
        of: find.byKey(ScanScreen.recentStripKey),
        matching: find.byType(ListView),
      ),
    );
    expect(strip.semanticChildCount, 10);
  });

  testWidgets('offline end to end: real ScanApi, failing client, picker, '
      'TOSS block, Back returns to Scan', (tester) async {
    final rules = loadRuleBook();
    final cache = InMemoryScanCache();
    var posts = 0;
    final client = http_test.MockClient((request) async {
      posts++;
      throw const SocketException('Network is unreachable');
    });
    final api = ScanApi(
      client: client,
      endpoint: Uri.parse('https://x.test/functions/v1/identify'),
      anonKey: 'anon',
      rules: rules,
      cache: cache,
      downscaler: (bytes) async => bytes,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cameraGatewayProvider.overrideWithValue(FakeCameraGateway()),
          ruleBookProvider.overrideWith((ref) => rules),
          scanCacheProvider.overrideWithValue(cache),
          diversionRepoProvider.overrideWithValue(InMemoryDiversionRepo()),
          scanApiProvider.overrideWith((ref) async => api),
        ],
        child: const SecondLookApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(ScanScreen.shutterKey));
    await tester.pumpAndSettle();

    expect(posts, 1);
    expect(find.byKey(const ValueKey('result-no-scan')), findsOneWidget);
    expect(find.textContaining("Can't reach the scanner"), findsOneWidget);
    expect(find.byType(CategoryPicker), findsOneWidget);

    // The real rule list has "Lithium and rechargeable batteries (...)".
    await tester.enterText(
      find.byKey(const ValueKey('picker-search')),
      'lithium',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('picker-row-battery_lithium')));
    await tester.pumpAndSettle();

    final block = tester.widget<PebbleCard>(
      find.descendant(
        of: find.byKey(const ValueKey('result-block')),
        matching: find.byType(PebbleCard),
      ),
    );
    expect(block.color, Tokens.tierColor(Tier.toss));
    expect(
      find.textContaining('Lithium and rechargeable batteries'),
      findsWidgets,
    );

    // One route was pushed, so Back lands on Scan.
    await tester.tap(find.byType(PebbleBackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
    expect(find.byKey(const ValueKey('result-no-scan')), findsNothing);
  });

  testWidgets('capture failure resets the identifying state and shows a '
      'snackbar', (tester) async {
    final camera = FakeCameraGateway(captureThrows: true);
    final api = FakeScanApi();
    await tester.pumpWidget(_app(camera: camera, api: api));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(ScanScreen.shutterKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(camera.captures, 1);
    expect(api.calls, 0);
    expect(find.text("Couldn't take the photo. Try again."), findsOneWidget);
    expect(find.text('Taking a look…'), findsNothing);
    expect(find.byKey(ScanScreen.progressKey), findsNothing);

    // Back to idle: the shutter works again.
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.byKey(ScanScreen.shutterKey));
    await tester.pump();
    expect(camera.captures, 2);
  });

  testWidgets('a scan service that fails to load is not reported as offline', (
    tester,
  ) async {
    final rules = loadRuleBook();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cameraGatewayProvider.overrideWithValue(FakeCameraGateway()),
          ruleBookProvider.overrideWith((ref) => rules),
          scanCacheProvider.overrideWithValue(InMemoryScanCache()),
          scanApiProvider.overrideWith((ref) async => throw StateError('boom')),
        ],
        child: const SecondLookApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(ScanScreen.shutterKey));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('result-no-scan')), findsOneWidget);
    expect(find.textContaining("couldn't tell what that is"), findsOneWidget);
    expect(find.textContaining("Can't reach the scanner"), findsNothing);
  });

  group('camera is released when Scan is not the visible destination', () {
    Future<void> openRecent(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('recent-tile-0')));
      await tester.pumpAndSettle();
    }

    Future<InMemoryScanCache> seeded() async {
      final cache = InMemoryScanCache();
      await cache.put('a', batteryScan);
      return cache;
    }

    testWidgets('pushed route: dispose on push, no init while on top, '
        'init on return', (tester) async {
      final camera = FakeCameraGateway();
      await tester.pumpWidget(_app(camera: camera, cache: await seeded()));
      await tester.pumpAndSettle();
      expect(camera.inits, 1);
      expect(camera.disposals, 0);

      await openRecent(tester);
      expect(find.text('Lithium-ion battery'), findsOneWidget);
      expect(camera.disposals, 1);
      expect(camera.inits, 1, reason: 'no init while /result is on top');

      tester.element(find.text('Lithium-ion battery')).pop();
      await tester.pumpAndSettle();
      expect(camera.inits, 2);
      expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
    });

    testWidgets('Impact tab: dispose on switch, init on return', (
      tester,
    ) async {
      final camera = FakeCameraGateway();
      await tester.pumpWidget(_app(camera: camera));
      await tester.pumpAndSettle();
      expect(camera.inits, 1);

      await tester.tap(find.byKey(AppShell.impactTabKey));
      await tester.pumpAndSettle();
      expect(camera.disposals, 1);
      expect(camera.inits, 1);

      await tester.tap(find.byKey(AppShell.scanTabKey));
      await tester.pumpAndSettle();
      expect(camera.inits, 2);
      expect(camera.disposals, 1);
    });

    testWidgets('identifying state survives a push mid-identify', (
      tester,
    ) async {
      final camera = FakeCameraGateway();
      final api = FakeScanApi();
      await tester.pumpWidget(
        _app(camera: camera, api: api, cache: await seeded()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ScanScreen.shutterKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Taking a look…'), findsOneWidget);

      // User switches tab mid-identify: camera is released, state kept.
      await tester.tap(find.byKey(AppShell.impactTabKey));
      await tester.pump(const Duration(milliseconds: 500));
      expect(camera.disposals, 1);
      await tester.tap(find.byKey(AppShell.scanTabKey));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Taking a look…'), findsOneWidget);
      expect(find.byKey(ScanScreen.progressKey), findsOneWidget);
    });

    testWidgets('denied page does not flicker to a spinner when revisited', (
      tester,
    ) async {
      final camera = FakeCameraGateway(initResult: false);
      await tester.pumpWidget(_app(camera: camera));
      await tester.pumpAndSettle();
      expect(find.text('Camera is off'), findsOneWidget);

      await tester.tap(find.text('Not sure? Pick from a list'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('result-no-scan')), findsOneWidget);

      tester.element(find.byKey(const ValueKey('result-no-scan'))).pop();
      await tester.pump();
      // Retried quietly: still the denied page, never a spinner.
      expect(camera.inits, 2);
      expect(find.text('Camera is off'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('app paused releases the camera without needing a frame, '
        'resumed restarts exactly once', (tester) async {
      final camera = FakeCameraGateway();
      await tester.pumpWidget(_app(camera: camera));
      await tester.pumpAndSettle();
      expect(camera.inits, 1);

      // Backgrounding disables frames before observers run; the release must
      // not wait for one.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(tester.binding.framesEnabled, isFalse);
      expect(camera.disposals, 1);
      expect(camera.inits, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(camera.inits, 2);
      expect(camera.disposals, 1);
      expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
    });

    testWidgets('a quiet retry from denied that finishes while hidden ends '
        'released', (tester) async {
      final retry = Completer<bool>();
      final camera = FakeCameraGateway(
        onInit: (call) async => call == 1 ? false : retry.future,
      );
      await tester.pumpWidget(_app(camera: camera));
      await tester.pumpAndSettle();
      expect(find.text('Camera is off'), findsOneWidget);

      // Away and back: starts a quiet retry that stays open.
      await tester.tap(find.text('Not sure? Pick from a list'));
      await tester.pumpAndSettle();
      tester.element(find.byKey(const ValueKey('result-no-scan'))).pop();
      await tester.pumpAndSettle();
      expect(camera.inits, 2);
      expect(find.text('Camera is off'), findsOneWidget);

      // Hide again while the retry is in flight, then let it succeed.
      await tester.tap(find.text('Not sure? Pick from a list'));
      await tester.pumpAndSettle();
      expect(camera.disposals, 0);
      retry.complete(true);
      await tester.pumpAndSettle();
      expect(camera.disposals, 1, reason: 'released, not left running');

      // Returning restarts it.
      tester.element(find.byKey(const ValueKey('result-no-scan'))).pop();
      await tester.pumpAndSettle();
      expect(camera.inits, 3);
      expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
    });

    testWidgets('paused mid-start then hidden ends released', (tester) async {
      final first = Completer<bool>();
      final camera = FakeCameraGateway(
        onInit: (call) => call == 1 ? first.future : Future.value(true),
      );
      await tester.pumpWidget(_app(camera: camera));
      await tester.pump(const Duration(milliseconds: 100));
      expect(camera.inits, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      // A start interrupted only by pausing is left alone.
      expect(camera.disposals, 0);

      // Hide Scan while still starting (want was already false).
      await tester.tap(find.byKey(AppShell.impactTabKey));
      await tester.pump(const Duration(milliseconds: 100));

      first.complete(true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(camera.disposals, 1, reason: 'finished while hidden: released');

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 100));
      expect(camera.inits, 1, reason: 'still hidden: no restart');

      await tester.tap(find.byKey(AppShell.scanTabKey));
      await tester.pumpAndSettle();
      expect(camera.inits, 2);
      expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
    });
  });

  group('Identify with AI is off (Settings)', () {
    const aiOff = AppSettings(identifyWithAi: false);

    testWidgets('shows the calm card: no camera, no shutter, no capture', (
      tester,
    ) async {
      final camera = FakeCameraGateway();
      final api = FakeScanApi();
      await tester.pumpWidget(_app(camera: camera, api: api, settings: aiOff));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(ScanScreen.aiOffKey), findsOneWidget);
      expect(find.text('AI scanning is off'), findsOneWidget);
      expect(find.text('Pick from a list'), findsOneWidget);
      expect(find.text('Turn on AI scanning in Settings'), findsOneWidget);
      expect(find.byKey(PebbleGearButton.buttonKey), findsOneWidget);
      expect(find.byKey(ScanScreen.shutterKey), findsNothing);
      expect(camera.inits, 0, reason: 'the camera must never start');
      expect(camera.captures, 0);
      expect(api.calls, 0);
    });

    testWidgets('Pick from a list opens the manual picker', (tester) async {
      await tester.pumpWidget(
        _app(camera: FakeCameraGateway(), settings: aiOff),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(PebbleButton, 'Pick from a list'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('result-no-scan')), findsOneWidget);
      expect(find.byType(CategoryPicker), findsOneWidget);
    });

    testWidgets('the Settings link opens Settings', (tester) async {
      await tester.pumpWidget(
        _app(camera: FakeCameraGateway(), settings: aiOff),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ScanScreen.aiOffSettingsKey));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
    });

    testWidgets('AI off wins over a denied camera', (tester) async {
      final camera = FakeCameraGateway(initResult: false);
      await tester.pumpWidget(_app(camera: camera, settings: aiOff));
      await tester.pumpAndSettle();
      expect(find.text('AI scanning is off'), findsOneWidget);
      expect(find.text('Camera is off'), findsNothing);
      expect(camera.inits, 0);
    });

    testWidgets('turning it on starts the camera; turning it off releases it', (
      tester,
    ) async {
      final camera = FakeCameraGateway();
      await tester.pumpWidget(_app(camera: camera, settings: aiOff));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SecondLookApp)),
      );
      expect(camera.inits, 0);

      container.read(settingsProvider.notifier).setIdentifyWithAi(true);
      await tester.pumpAndSettle();
      expect(camera.inits, 1);
      expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
      expect(find.text('AI scanning is off'), findsNothing);

      container.read(settingsProvider.notifier).setIdentifyWithAi(false);
      await tester.pumpAndSettle();
      expect(camera.disposals, 1);
      expect(find.byKey(ScanScreen.shutterKey), findsNothing);
      expect(find.text('AI scanning is off'), findsOneWidget);
    });
  });

  group('shutter feedback', () {
    Future<List<String>> run(WidgetTester tester, AppSettings settings) async {
      final haptics = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final api = FakeScanApi();
      await tester.pumpWidget(
        _app(camera: FakeCameraGateway(), api: api, settings: settings),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ScanScreen.shutterKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      return haptics;
    }

    testWidgets('taps and confirms with haptics when they are on', (
      tester,
    ) async {
      final haptics = await run(tester, const AppSettings());
      expect(haptics, contains('HapticFeedbackType.selectionClick'));
      expect(haptics, contains('HapticFeedbackType.mediumImpact'));
    });

    testWidgets('stays silent when haptics are off', (tester) async {
      final haptics = await run(tester, const AppSettings(haptics: false));
      expect(haptics, isEmpty);
    });
  });

  group('layout', () {
    for (final (size, scale) in [
      (const Size(320, 568), 1.0),
      (const Size(320, 568), 1.3),
      (const Size(390, 844), 1.3),
    ]) {
      testWidgets('no overflow at $size, text x$scale, with recent scans '
          'and while identifying', (tester) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        final cache = InMemoryScanCache();
        await cache.put('a', batteryScan);
        final api = FakeScanApi();
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(scale),
            ),
            child: _app(camera: FakeCameraGateway(), api: api, cache: cache),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(ScanScreen.shutterKey).hitTestable(), findsOneWidget);

        await tester.tap(find.byKey(ScanScreen.shutterKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Taking a look…'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'identifying with reduced motion shows still dots and settles',
      (tester) async {
        final api = FakeScanApi();
        await tester.pumpWidget(
          _app(
            camera: FakeCameraGateway(),
            api: api,
            settings: const AppSettings(reduceMotion: ReduceMotion.on),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ScanScreen.shutterKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byKey(ScanScreen.progressKey), findsOneWidget);
        // No running ticker: the tree settles while still identifying.
        await tester.pumpAndSettle();
        expect(find.text('Taking a look…'), findsOneWidget);
      },
    );
  });

  for (final size in [const Size(320, 568), const Size(390, 844)]) {
    testWidgets('scan header does not overflow at $size with large text', (
      tester,
    ) async {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          camera: FakeCameraGateway(),
          settings: const AppSettings(textScale: TextScaleChoice.large),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(ScanScreen.brandKey), findsOneWidget);
      expect(find.text('What are you about to throw out?'), findsOneWidget);
      expect(find.byKey(PebbleGearButton.buttonKey), findsOneWidget);
    });
  }
}
