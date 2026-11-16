import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/app.dart';
import 'package:second_look/data/scan_api.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/features/scan/scan_screen.dart';
import 'package:second_look/providers.dart';

import '../support/fakes.dart';
import '../support/load_fonts.dart';

Widget _app({
  required CameraGateway camera,
  FakeScanApi? api,
  ScanCache? cache,
}) {
  final rules = loadRuleBook();
  return ProviderScope(
    overrides: [
      cameraGatewayProvider.overrideWithValue(camera),
      ruleBookProvider.overrideWith((ref) => rules),
      scanCacheProvider.overrideWithValue(cache ?? InMemoryScanCache()),
      if (api != null) scanApiProvider.overrideWith((ref) async => api),
    ],
    child: const SecondLookApp(),
  );
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('camera permission denied shows manual picker entry, not a crash',
      (tester) async {
    await tester.pumpWidget(_app(camera: FakeCameraGateway(initResult: false)));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Camera is off'), findsOneWidget);
    expect(find.text('Open Settings'), findsOneWidget);
    expect(find.text('Pick from list'), findsOneWidget);
    expect(find.byKey(ScanScreen.shutterKey), findsNothing);

    await tester.tap(find.text('Pick from list'));
    await tester.pumpAndSettle();
    // Result screen with no scan: the picker placeholder (Task 13).
    expect(find.byKey(const ValueKey('result-no-scan')), findsOneWidget);
  });

  testWidgets('tapping shutter shows progress then navigates to result',
      (tester) async {
    final camera = FakeCameraGateway();
    final api = FakeScanApi();
    await tester.pumpWidget(_app(camera: camera, api: api));
    await tester.pumpAndSettle();

    expect(find.text("Point at something you're about to throw out"),
        findsOneWidget);
    await tester.tap(find.byKey(ScanScreen.shutterKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(camera.captures, 1);
    expect(api.calls, 1);
    expect(find.text('Identifying…'), findsOneWidget);
    expect(find.text('Usually takes about 3 seconds. Times out after 8.'),
        findsOneWidget);
    expect(find.byKey(ScanScreen.progressKey), findsOneWidget);

    // Shutter is disabled while identifying: a second tap does nothing.
    await tester.tap(find.byKey(ScanScreen.shutterKey), warnIfMissed: false);
    await tester.pump();
    expect(camera.captures, 1);

    api.completer.complete(const ScanOutcome.success(batteryScan));
    await tester.pumpAndSettle();

    expect(find.text('Lithium-ion battery'), findsOneWidget);
    expect(find.text('92% sure'), findsOneWidget);
  });

  testWidgets('failed identify navigates to result with the failure message',
      (tester) async {
    final api = FakeScanApi();
    await tester.pumpWidget(_app(camera: FakeCameraGateway(), api: api));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(ScanScreen.shutterKey));
    await tester.pump();
    api.completer.complete(const ScanOutcome.failed(ScanFailure.offline));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('result-no-scan')), findsOneWidget);
    expect(find.textContaining('offline'), findsWidgets);
  });

  testWidgets('recent strip shows cached scans and tapping reopens the result',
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
  });
}
