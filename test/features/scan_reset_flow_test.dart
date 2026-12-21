import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:second_look/app.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/data/listing_repo.dart';
import 'package:second_look/data/scan_api.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/features/scan/scan_screen.dart';
import 'package:second_look/features/toss/toss_screen.dart'
    show tileProviderFactoryProvider;
import 'package:second_look/providers.dart';
import 'package:second_look/widgets/pebble_button.dart';

import '../support/fakes.dart';
import '../support/load_fonts.dart';

/// Answers every identify call at once with [scan].
class _QuickApi extends Fake implements ScanApi {
  _QuickApi(this.scan);

  final ScanResult scan;
  int calls = 0;

  @override
  Future<ScanOutcome> identify(Uint8List jpegBytes) async {
    calls++;
    return ScanOutcome.success(scan);
  }
}

const _cable = ScanResult(
  itemName: 'USB-C charger',
  kind: ItemKind.object,
  categoryId: 'ewaste_charger_cable',
  confidence: 0.9,
  condition: Condition.good,
  daysLeft: null,
  reusable: true,
);

const _home = UserLocation(LatLng(42.35, -71.07), isFallback: false);

class _Rig {
  _Rig(ScanResult scan, {this._scanApi}) : api = _QuickApi(scan);

  final camera = FakeCameraGateway();
  final _QuickApi api;
  final ScanApi? _scanApi;
  final store = FakeListingStore();
  final logged = <(Tier, String)>[];

  List<Override> get overrides => [
    cameraGatewayProvider.overrideWithValue(camera),
    ruleBookProvider.overrideWith((ref) => loadRuleBook()),
    scanCacheProvider.overrideWithValue(InMemoryScanCache()),
    scanApiProvider.overrideWith((ref) async => _scanApi ?? api),
    diversionLoggerProvider.overrideWithValue((
      Tier tier,
      DisposalRule rule,
    ) async {
      logged.add((tier, rule.id));
    }),
    dropOffRepoProvider.overrideWith((ref) => FakeDropOffRepo(const [])),
    locationProvider.overrideWith((ref) => _home),
    tileProviderFactoryProvider.overrideWithValue(BlankTileProvider.new),
    listingStoreProvider.overrideWithValue(store),
    listingRepoProvider.overrideWithValue(
      ListingRepo(store, photoPreparer: (b) async => null),
    ),
    deviceIdProvider.overrideWith((ref) => 'dev-1'),
    photoPickerProvider.overrideWithValue(FakePhotoPicker(null)),
  ];
}

Future<void> _pump(WidgetTester tester, _Rig rig) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(overrides: rig.overrides, child: const SecondLookApp()),
  );
  await tester.pumpAndSettle();
}

Future<void> _scanToResult(WidgetTester tester) async {
  await tester.tap(find.byKey(ScanScreen.shutterKey));
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('result-block')), findsOneWidget);
}

/// Scan is clean and usable again: no overlay, no frozen frame, and a second
/// shutter tap starts a second identify.
Future<void> _expectScanReady(
  WidgetTester tester,
  _Rig rig, {
  required int identifiesSoFar,
}) async {
  expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
  expect(find.text('Taking a look…'), findsNothing);
  expect(find.byKey(ScanScreen.progressKey), findsNothing);
  expect(
    // The logo is an Image too; the frozen frame is the in-memory one.
    find.byWidgetPredicate((w) => w is Image && w.image is MemoryImage),
    findsNothing,
    reason: 'frozen frame is gone',
  );
  expect(find.text('What are you about to throw out?'), findsOneWidget);

  await tester.tap(find.byKey(ScanScreen.shutterKey));
  await tester.pumpAndSettle();
  expect(rig.api.calls, identifiesSoFar + 1, reason: 'shutter was enabled');
  expect(rig.camera.captures, identifiesSoFar + 1);
  expect(
    find.byKey(const ValueKey('result-block')),
    findsOneWidget,
    reason: 'second scan reached Result',
  );
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets(
    'Toss: shutter -> Result -> Toss -> I dropped it off -> Scan is ready '
    'for a second scan',
    (tester) async {
      final rig = _Rig(batteryScan);
      await _pump(tester, rig);
      await _scanToResult(tester);

      await tester.tap(find.byKey(const ValueKey('result-block')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('I dropped it off'));
      await tester.pumpAndSettle();

      expect(rig.logged, [(Tier.toss, 'battery_lithium')]);
      await _expectScanReady(tester, rig, identifiesSoFar: 1);
    },
  );

  testWidgets('Toss trash-bound: Got it also leaves Scan ready', (
    tester,
  ) async {
    final rig = _Rig(
      const ScanResult(
        itemName: 'AA battery',
        kind: ItemKind.object,
        categoryId: 'battery_alkaline',
        confidence: 0.9,
        condition: Condition.poor,
        daysLeft: null,
        reusable: false,
      ),
    );
    await _pump(tester, rig);
    await _scanToResult(tester);

    await tester.tap(find.byKey(const ValueKey('result-block')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();

    expect(rig.logged, isEmpty);
    await _expectScanReady(tester, rig, identifiesSoFar: 1);
  });

  testWidgets('List item: shutter -> Result -> Give -> List yours -> List item '
      '-> Scan is ready', (tester) async {
    final rig = _Rig(_cable);
    await _pump(tester, rig);
    await _scanToResult(tester);

    // Use is the tall block (this category has a reuse tip); Give is row 1.
    await tester.tap(find.byKey(const ValueKey('result-row-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('List yours'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('List item'));
    await tester.pumpAndSettle();

    expect(rig.store.inserts, hasLength(1));
    expect(rig.logged, [(Tier.give, 'ewaste_charger_cable')]);
    await _expectScanReady(tester, rig, identifiesSoFar: 1);
  });

  testWidgets('Back from Result: Scan is ready for a second scan', (
    tester,
  ) async {
    final rig = _Rig(batteryScan);
    await _pump(tester, rig);
    await _scanToResult(tester);

    await tester.tap(find.byType(PebbleBackButton));
    await tester.pumpAndSettle();

    await _expectScanReady(tester, rig, identifiesSoFar: 1);
  });

  testWidgets('a result that arrives after the user left Scan is dropped, '
      'not pushed', (tester) async {
    final slow = FakeScanApi();
    final rig = _Rig(batteryScan, scanApi: slow);
    await _pump(tester, rig);

    await tester.tap(find.byKey(ScanScreen.shutterKey));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Taking a look…'), findsOneWidget);

    // Leave for the Impact tab while identify is in flight, then the answer
    // arrives while Scan is hidden.
    await tester.tap(find.byKey(AppShell.impactTabKey));
    await tester.pump(const Duration(milliseconds: 500));
    slow.completer.complete(const ScanOutcome.success(batteryScan));
    await tester.pump(const Duration(milliseconds: 500));

    // No stale Result on top of Impact.
    expect(find.byKey(const ValueKey('result-block')), findsNothing);

    // Back on Scan: clean, not stuck.
    await tester.tap(find.byKey(AppShell.scanTabKey));
    await tester.pumpAndSettle();
    expect(find.text('Taking a look…'), findsNothing);
    expect(
      find.byWidgetPredicate((w) => w is Image && w.image is MemoryImage),
      findsNothing,
    );
    expect(find.text('What are you about to throw out?'), findsOneWidget);
  });
}
