import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:latlong2/latlong.dart';
import 'package:second_look/app.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/data/dropoff_repo.dart';
import 'package:second_look/data/listing_repo.dart';
import 'package:second_look/data/photo_picker.dart';
import 'package:second_look/data/settings_repo.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/features/scan/scan_screen.dart';
import 'package:second_look/features/give/give_screen.dart';
import 'package:second_look/features/give/list_item_screen.dart';
import 'package:second_look/features/impact/impact_screen.dart';
import 'package:second_look/features/toss/toss_screen.dart'
    show urlLauncherProvider;
import 'package:second_look/providers.dart';
import 'package:second_look/theme/app_theme.dart';
import 'package:second_look/widgets/widgets.dart';

import '../support/fakes.dart';
import '../support/load_fonts.dart';

const _home = UserLocation(LatLng(42.35, -71.07), isFallback: false);
const _fallback = UserLocation(kFallbackLocation, isFallback: true);

const _cableScan = ScanResult(
  itemName: 'USB-C charger',
  kind: ItemKind.object,
  categoryId: 'ewaste_charger_cable',
  confidence: 0.9,
  condition: Condition.good,
  daysLeft: null,
  reusable: true,
);

const _cat = 'ewaste_charger_cable';
const _friendly = "Can't reach the swap board right now. Try again.";

Listing _l(
  String id,
  String title, {
  double dLat = 0,
  bool demo = false,
  String category = _cat,
}) => Listing(
  id: id,
  title: title,
  categoryId: category,
  lat: _home.point.latitude + dLat,
  lng: _home.point.longitude,
  isDemo: demo,
);

DropOff _pantry({
  String name = 'Neighborhood pantry',
  double meters = 640,
  String? address = '215 Example St',
}) => DropOff(
  name: name,
  lat: 42.351,
  lng: -71.071,
  address: address,
  distanceMeters: meters,
  source: 'OpenStreetMap',
);

ScanResult _scanNamed(String name) => ScanResult(
  itemName: name,
  kind: ItemKind.object,
  categoryId: _cat,
  confidence: 0.9,
  condition: Condition.good,
  daysLeft: null,
  reusable: true,
);

Uint8List _jpeg() =>
    Uint8List.fromList(img.encodeJpg(img.Image(width: 64, height: 48)));

class _Harness {
  _Harness({
    List<Listing> listings = const [],
    this.location = _home,
    List<DropOff> pantries = const [],
    Uint8List? photo,
    bool pickerThrows = false,
    this.logger,
    this.settings = const AppSettings(),
    InMemoryDiversionRepo? diversions,
    this._listingRepo,
  }) : store = FakeListingStore(listings: listings),
       pantryRepo = FakeDropOffRepo(pantries),
       picker = FakePhotoPicker(photo, throws: pickerThrows),
       diversions = diversions ?? InMemoryDiversionRepo();

  final InMemoryDiversionRepo diversions;
  final AppSettings settings;

  /// Replaces the default logger (which writes to [diversions]).
  final DiversionLogger? logger;
  final ListingRepo Function(FakeListingStore store)? _listingRepo;

  final FakeListingStore store;
  final FakeDropOffRepo pantryRepo;
  final FakePhotoPicker picker;
  final UserLocation location;
  final List<Uri> launched = [];

  List<Override> get overrides => [
    initialSettingsProvider.overrideWithValue(settings),
    ruleBookProvider.overrideWith((ref) => loadRuleBook()),
    // I gave it away / a saved listing lands on the Scan tab (routed tests).
    cameraGatewayProvider.overrideWithValue(FakeCameraGateway()),
    scanCacheProvider.overrideWithValue(InMemoryScanCache()),
    listingStoreProvider.overrideWithValue(store),
    // Photo preparation inline: isolates do not mix with the test clock.
    listingRepoProvider.overrideWithValue(
      _listingRepo?.call(store) ??
          ListingRepo(store, photoPreparer: (b) async => preparePhotoJpeg(b)),
    ),
    diversionRepoProvider.overrideWithValue(diversions),
    if (logger != null) diversionLoggerProvider.overrideWithValue(logger!),
    dropOffRepoProvider.overrideWith((ref) => pantryRepo),
    locationProvider.overrideWith((ref) => location),
    deviceIdProvider.overrideWith((ref) => 'dev-1'),
    photoPickerProvider.overrideWithValue(picker),
    urlLauncherProvider.overrideWithValue((uri) async {
      launched.add(uri);
      return true;
    }),
  ];

  Widget giveApp(ScanResult scan, {Future<void> Function()? onDone}) =>
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          theme: buildTheme(),
          home: GiveScreen(scan: scan, onDone: onDone),
        ),
      );

  Widget routedApp(ScanResult scan) => ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(
      theme: buildTheme(),
      routerConfig: buildRouter(initialLocation: '/give', initialExtra: scan),
    ),
  );

  Widget formApp(ScanResult scan) => ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: buildTheme(),
      home: ListItemScreen(scan: scan),
    ),
  );
}

Future<void> _show(
  WidgetTester tester,
  Widget app, {
  double width = 390,
  double height = 844,
}) async {
  tester.view.physicalSize = Size(width * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);

  group('Give (object)', () {
    testWidgets('shows similar-item count and the browse list', (tester) async {
      final h = _Harness(
        listings: [
          _l('c', 'Phone charger bundle', dLat: 0.008),
          _l('a', 'USB-C cable, 2 m', dLat: 0.002),
          _l('b', 'Laptop charger, 65 W', dLat: 0.005),
          _l('x', 'A desk lamp', category: 'bulb_led'),
        ],
      );
      await _show(tester, h.giveApp(_cableScan));

      expect(find.text('USB-C charger'), findsOneWidget);
      expect(find.text('3 similar items listed nearby'), findsOneWidget);
      expect(find.text('Claim'), findsNWidgets(3));
      expect(find.text('A desk lamp'), findsNothing);
      final ys = [
        for (final n in [
          'USB-C cable, 2 m',
          'Laptop charger, 65 W',
          'Phone charger bundle',
        ])
          tester.getTopLeft(find.text(n)).dy,
      ];
      expect(ys, orderedEquals([...ys]..sort()));
      expect(find.text('List yours'), findsOneWidget);
      expect(find.text('demo'), findsNothing);
      // 0.002 deg of latitude is about 222 m.
      expect(find.textContaining('0.1 mi'), findsOneWidget);
    });

    testWidgets('demo listings show the demo tag, real ones do not', (
      tester,
    ) async {
      final h = _Harness(
        listings: [
          _l('a', 'Seeded cable', dLat: 0.001, demo: true),
          _l('b', 'Real cable', dLat: 0.002),
        ],
      );
      await _show(tester, h.giveApp(_cableScan));

      expect(find.text('demo'), findsOneWidget);
    });

    testWidgets('singular wording and the empty state', (tester) async {
      final one = _Harness(listings: [_l('a', 'Cable')]);
      await _show(tester, one.giveApp(_cableScan));
      expect(find.text('1 similar item listed nearby'), findsOneWidget);

      final none = _Harness();
      await _show(tester, none.giveApp(_cableScan));
      expect(find.text('No similar items listed nearby yet'), findsOneWidget);
      expect(find.text('Claim'), findsNothing);
      expect(find.text('List yours'), findsOneWidget);
    });

    testWidgets('a failing store shows the empty state, not an error', (
      tester,
    ) async {
      final h = _Harness(listings: [_l('a', 'Cable')]);
      h.store.failNearby = true;
      await _show(tester, h.giveApp(_cableScan));

      expect(find.text('No similar items listed nearby yet'), findsOneWidget);
    });

    testWidgets('fallback location shows the near-Northeastern note', (
      tester,
    ) async {
      final h = _Harness(location: _fallback);
      await _show(tester, h.giveApp(_cableScan));

      expect(
        find.text('Showing listings near Northeastern. Location is off.'),
        findsOneWidget,
      );
    });

    testWidgets('claiming removes the row and says Claimed', (tester) async {
      final h = _Harness(
        listings: [_l('a', 'Cable A', dLat: 0.001), _l('b', 'Cable B')],
      );
      await _show(tester, h.giveApp(_cableScan));

      await tester.tap(find.widgetWithText(PebbleButton, 'Claim').first);
      await tester.pumpAndSettle();

      expect(h.store.claimCalls.single.id, 'b');
      expect(h.store.claimCalls.single.deviceId, 'dev-1');
      // A clear confirmation names the item, with a Done button.
      expect(find.text('Claimed'), findsOneWidget);
      expect(
        find.text('“Cable B” is yours and is off the board now.'),
        findsOneWidget,
      );
      expect(find.text('Cable B'), findsNothing);
      expect(find.text('Cable A'), findsOneWidget);
      expect(find.text('1 similar item listed nearby'), findsOneWidget);
      // Optimistic removal: no refetch was needed.
      expect(h.store.nearbyCalls, 1);
    });

    testWidgets('a repeat claim says so and refetches', (tester) async {
      final h = _Harness(listings: [_l('a', 'Cable A')]);
      await _show(tester, h.giveApp(_cableScan));
      // This device already claimed it elsewhere.
      await h.store.claim('a', 'dev-1');
      h.store.claimOverride = null;

      await tester.tap(find.text('Claim'));
      await tester.pumpAndSettle();

      expect(find.text('You already claimed this'), findsOneWidget);
      expect(h.store.nearbyCalls, 2);
      expect(find.text('Cable A'), findsNothing);
    });

    testWidgets('an unavailable claim says someone else got there first', (
      tester,
    ) async {
      final h = _Harness(
        listings: [_l('a', 'Cable A'), _l('b', 'Cable B', dLat: 0.002)],
      );
      h.store.claimOverride = ClaimResult.unavailable;
      await _show(tester, h.giveApp(_cableScan));

      await tester.tap(find.widgetWithText(PebbleButton, 'Claim').first);
      await tester.pumpAndSettle();

      expect(find.text('Someone else got there first'), findsOneWidget);
      // Refetched: the closed listing is gone, the other remains.
      expect(h.store.nearbyCalls, 2);
      expect(find.text('Cable A'), findsNothing);
      expect(find.text('Cable B'), findsOneWidget);
    });

    testWidgets('a claim that cannot reach the board keeps the row', (
      tester,
    ) async {
      final h = _Harness(listings: [_l('a', 'Cable A')]);
      h.store.failClaim = true;
      await _show(tester, h.giveApp(_cableScan));

      await tester.tap(find.text('Claim'));
      await tester.pumpAndSettle();

      expect(find.text(_friendly), findsOneWidget);
      expect(find.text('Cable A'), findsOneWidget);
    });

    testWidgets('Claim is disabled while a claim is in flight', (tester) async {
      final h = _Harness(listings: [_l('a', 'Cable A')]);
      h.store.claimGate = Completer<void>();
      await _show(tester, h.giveApp(_cableScan));

      await tester.tap(find.text('Claim'));
      await tester.pump();
      // The button shows a spinner and cannot be tapped again.
      expect(find.text('Claim'), findsNothing);
      expect(
        tester.widget<PebbleButton>(find.byType(PebbleButton).first).onPressed,
        isNull,
      );
      expect(h.store.claimCalls, hasLength(1));

      h.store.claimGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Claimed'), findsOneWidget);
    });

    testWidgets('long titles wrap without overflow at 320 wide', (
      tester,
    ) async {
      final h = _Harness(
        listings: [
          _l(
            'a',
            'A very long listing title that should wrap onto a second line '
                'and then be cut off safely',
            demo: true,
          ),
        ],
        location: _fallback,
      );
      await _show(tester, h.giveApp(_cableScan), width: 320, height: 640);

      expect(tester.takeException(), isNull);
      expect(find.text('Claim'), findsOneWidget);
      final size = tester.getSize(find.widgetWithText(PebbleButton, 'Claim'));
      expect(size.height, greaterThanOrEqualTo(48));
    });

    testWidgets('distances follow the units setting', (tester) async {
      final h = _Harness(
        listings: [_l('a', 'Cable A', dLat: 0.002)],
        settings: const AppSettings(units: DistanceUnit.metric),
      );
      await _show(tester, h.giveApp(_cableScan));

      // About 222 m.
      expect(find.text('220 m'), findsOneWidget);
      expect(find.textContaining(' mi'), findsNothing);
    });

    testWidgets('turning demo listings off hides seeded rows', (tester) async {
      final h = _Harness(
        listings: [
          _l('a', 'Seeded cable', dLat: 0.001, demo: true),
          _l('b', 'Real cable', dLat: 0.002),
        ],
        settings: const AppSettings(showDemoListings: false),
      );
      await _show(tester, h.giveApp(_cableScan));

      expect(find.text('Seeded cable'), findsNothing);
      expect(find.text('Real cable'), findsOneWidget);
      expect(find.text('demo'), findsNothing);
    });

    testWidgets('the empty state invites the first listing', (tester) async {
      final h = _Harness();
      await _show(tester, h.giveApp(_cableScan));

      expect(find.text('Nothing listed yet'), findsOneWidget);
      expect(
        find.text('List yours and a neighbor can claim it.'),
        findsOneWidget,
      );
    });

    testWidgets('large text at 320 wide does not overflow', (tester) async {
      final h = _Harness(
        listings: [_l('a', 'Cable with a fairly long name', demo: true)],
        location: _fallback,
      );
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _show(tester, h.giveApp(_cableScan), width: 320, height: 568);

      expect(tester.takeException(), isNull);
    });

    testWidgets('List yours opens the form; listing goes to the Scan tab', (
      tester,
    ) async {
      final h = _Harness();
      await _show(tester, h.routedApp(_cableScan));
      expect(find.text('No similar items listed nearby yet'), findsOneWidget);

      await tester.tap(find.text('List yours'));
      await tester.pumpAndSettle();

      expect(find.text('List an item'), findsOneWidget);
      expect(find.text('List item'), findsOneWidget);

      await tester.tap(find.text('List item'));
      await tester.pumpAndSettle();

      expect(find.text('Listed'), findsOneWidget);
      expect(find.text('List an item'), findsNothing);
      // Listing logged the GIVE, so the app lands on the Scan tab root (not
      // back on Give or Result, where the item could be logged again).
      expect(find.byType(GiveScreen), findsNothing);
      expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
      expect(h.store.inserts, hasLength(1));
    });
  });

  group('Give (food)', () {
    testWidgets('shows the nearest pantry instead of listings', (tester) async {
      final h = _Harness(
        pantries: [_pantry()],
        listings: [_l('a', 'Cable', category: 'food_scraps')],
      );
      await _show(tester, h.giveApp(bananaScan));

      expect(h.pantryRepo.calls.single.key, kPantryKey);
      expect(h.pantryRepo.calls.single.lat, _home.point.latitude);
      expect(find.text('Bananas'), findsOneWidget);
      expect(find.text('2 days left'), findsOneWidget);
      expect(find.text('Neighborhood pantry'), findsOneWidget);
      expect(find.text('0.4 mi · 215 Example St'), findsOneWidget);
      expect(
        find.text(
          'Pantries usually take sealed, unexpired food. Check with them '
          'before dropping off fresh produce.',
        ),
        findsOneWidget,
      );
      expect(find.text('Directions'), findsOneWidget);
      expect(find.text('Claim'), findsNothing);
      expect(find.text('List yours'), findsNothing);
      expect(find.textContaining('similar item'), findsNothing);
      expect(h.store.nearbyCalls, 0);
    });

    testWidgets('Directions opens the map at the pantry', (tester) async {
      final h = _Harness(pantries: [_pantry()]);
      await _show(tester, h.giveApp(bananaScan));

      await tester.tap(find.text('Directions'));
      await tester.pumpAndSettle();

      expect(h.launched.single.toString(), contains('42.351,-71.071'));
    });

    testWidgets('no pantry found shows an honest empty state', (tester) async {
      final h = _Harness();
      await _show(tester, h.giveApp(bananaScan));

      expect(find.text('No pantry found nearby'), findsOneWidget);
      expect(find.text('Directions'), findsNothing);
      // The note about what pantries accept still applies.
      expect(find.textContaining('Pantries usually take'), findsOneWidget);
    });

    testWidgets('I gave it away runs onDone and says so', (tester) async {
      var done = 0;
      final h = _Harness(pantries: [_pantry()]);
      await _show(tester, h.giveApp(bananaScan, onDone: () async => done++));

      await tester.tap(find.text('I gave it away'));
      await tester.pumpAndSettle();

      expect(done, 1);
      expect(find.text('You gave it away. Thank you!'), findsOneWidget);
    });
  });

  group('Give (food) completion navigation', () {
    testWidgets(
      'I gave it away goes to the Scan tab root, not back to Result',
      (tester) async {
        final h = _Harness(pantries: [_pantry()]);
        final router = buildRouter(initialLocation: '/scan');
        addTearDown(router.dispose);
        await _show(
          tester,
          ProviderScope(
            overrides: h.overrides,
            child: MaterialApp.router(
              theme: buildTheme(),
              routerConfig: router,
            ),
          ),
        );
        router.push('/result');
        await tester.pumpAndSettle();
        router.push('/give', extra: bananaScan);
        await tester.pumpAndSettle();

        await tester.tap(find.text('I gave it away'));
        await tester.pumpAndSettle();

        expect(find.byType(GiveScreen), findsNothing);
        expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
        expect(router.canPop(), isFalse);
        expect(h.diversions.logged.single.tier, Tier.give);
      },
    );
  });

  group('List an item', () {
    testWidgets('prefills the title and shows category and location', (
      tester,
    ) async {
      final h = _Harness();
      await _show(tester, h.formApp(_cableScan));

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'USB-C charger',
      );
      expect(find.text('Chargers, cords and cables'), findsOneWidget);
      expect(find.text('Add a photo (optional)'), findsOneWidget);
      expect(find.text('Your current location'), findsOneWidget);
      expect(find.textContaining('near Northeastern'), findsNothing);
    });

    testWidgets('says why a blank title cannot be listed, and that location '
        'is approximate', (tester) async {
      final h = _Harness();
      await _show(tester, h.formApp(_cableScan));

      expect(
        find.text('Add a short title so neighbors know what it is.'),
        findsNothing,
      );
      expect(find.textContaining('approximate area'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '  ');
      await tester.pump();
      expect(
        find.text('Add a short title so neighbors know what it is.'),
        findsOneWidget,
      );
    });

    testWidgets('a 130-character item name is cut to 120 in the field', (
      tester,
    ) async {
      final h = _Harness();
      await _show(tester, h.formApp(_scanNamed('a' * 130)));

      final text = tester
          .widget<TextField>(find.byType(TextField))
          .controller!
          .text;
      expect(text, 'a' * 120);

      await tester.tap(find.text('List item'));
      await tester.pumpAndSettle();
      expect(h.store.inserts.single.title, 'a' * 120);
    });

    testWidgets('prefill never splits an emoji at the 120 boundary', (
      tester,
    ) async {
      final h = _Harness();
      await _show(tester, h.formApp(_scanNamed('${'a' * 119}\u{1F600}bbb')));

      final text = tester
          .widget<TextField>(find.byType(TextField))
          .controller!
          .text;
      expect(text.runes.length, 120);
      expect(text.endsWith('\u{1F600}'), isTrue);
    });

    testWidgets('a blank item name leaves List item disabled', (tester) async {
      final h = _Harness();
      await _show(tester, h.formApp(_scanNamed('   ')));

      expect(
        tester
            .widget<PebbleButton>(
              find.widgetWithText(PebbleButton, 'List item'),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('fallback location is labelled Northeastern campus', (
      tester,
    ) async {
      final h = _Harness(location: _fallback);
      await _show(tester, h.formApp(_cableScan));

      expect(find.text('Northeastern campus'), findsOneWidget);
      expect(
        find.text('Location is off, so this uses the Northeastern campus.'),
        findsOneWidget,
      );
    });

    testWidgets('submit inserts the edited title with device and location', (
      tester,
    ) async {
      final h = _Harness();
      await _show(tester, h.formApp(_cableScan));

      await tester.enterText(find.byType(TextField), 'Spare USB-C charger');
      await tester.tap(find.text('List item'));
      await tester.pumpAndSettle();

      final row = h.store.inserts.single;
      expect(row.title, 'Spare USB-C charger');
      expect(row.deviceId, 'dev-1');
      expect(row.categoryId, _cat);
      expect(row.lat, _home.point.latitude);
      expect(row.lng, _home.point.longitude);
      expect(row.photoUrl, isNull);
      expect(find.text('Listed'), findsOneWidget);
    });

    group('logs a GIVE diversion when the listing is created', () {
      testWidgets('a successful listing logs one GIVE with the scan rule', (
        tester,
      ) async {
        final h = _Harness();
        await _show(tester, h.formApp(_cableScan));
        await tester.tap(find.text('List item'));
        await tester.pumpAndSettle();

        expect(h.store.inserts, hasLength(1));
        expect(h.diversions.logged, hasLength(1));
        expect(h.diversions.logged.single.tier, Tier.give);
        expect(h.diversions.logged.single.rule.id, _cat);
      });

      testWidgets('listing without the photo also logs', (tester) async {
        final h = _Harness(photo: _jpeg());
        h.store.failUpload = true;
        await _show(tester, h.formApp(_cableScan));
        await tester.tap(find.text('Add a photo (optional)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Take a photo'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('List item'));
        await tester.pumpAndSettle();

        expect(find.text('Listed without the photo.'), findsOneWidget);
        expect(h.diversions.logged.single.tier, Tier.give);
      });

      testWidgets('a store failure logs nothing', (tester) async {
        final h = _Harness();
        h.store.failInsert = true;
        await _show(tester, h.formApp(_cableScan));
        await tester.tap(find.text('List item'));
        await tester.pumpAndSettle();

        expect(find.text(_friendly), findsOneWidget);
        expect(h.diversions.logged, isEmpty);
      });

      testWidgets('an invalid listing logs nothing', (tester) async {
        final h = _Harness(listingRepo: _InvalidListingRepo.new);
        await _show(tester, h.formApp(_cableScan));
        await tester.tap(find.text('List item'));
        await tester.pumpAndSettle();

        expect(find.text('Add a title for your item.'), findsOneWidget);
        expect(h.diversions.logged, isEmpty);
      });

      testWidgets('a double tap logs once', (tester) async {
        final gate = Completer<void>();
        final repo = _GatedDiversionRepo(gate.future);
        final h = _Harness(diversions: repo);
        await _show(tester, h.formApp(_cableScan));

        await tester.tap(find.text('List item'));
        await tester.pump();
        await tester.tap(find.byType(PebbleButton), warnIfMissed: false);
        await tester.pump();
        gate.complete();
        await tester.pumpAndSettle();

        expect(h.store.inserts, hasLength(1));
        expect(repo.logged, hasLength(1));
      });

      testWidgets('a logger that throws does not break listing', (
        tester,
      ) async {
        final h = _Harness(
          logger: (tier, rule) async => throw StateError('disk full'),
        );
        await _show(tester, h.routedApp(_cableScan));
        await tester.tap(find.text('List yours'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('List item'));
        await tester.pumpAndSettle();

        expect(h.store.inserts, hasLength(1));
        expect(find.text('Listed'), findsOneWidget);
        expect(find.text('List an item'), findsNothing);
        expect(h.diversions.logged, isEmpty);
        expect(tester.takeException(), isNull);
      });

      testWidgets('claiming a listing logs nothing', (tester) async {
        final h = _Harness(listings: [_l('b', 'Cable B')]);
        await _show(tester, h.giveApp(_cableScan));
        await tester.tap(find.widgetWithText(PebbleButton, 'Claim').first);
        await tester.pumpAndSettle();

        expect(find.text('Claimed'), findsOneWidget);
        expect(h.diversions.logged, isEmpty);
      });

      testWidgets('Impact shows the Give count after listing', (tester) async {
        final h = _Harness();
        final router = buildRouter(
          initialLocation: '/give',
          initialExtra: _cableScan,
        );
        addTearDown(router.dispose);
        await _show(
          tester,
          ProviderScope(
            overrides: h.overrides,
            child: MaterialApp.router(
              theme: buildTheme(),
              routerConfig: router,
            ),
          ),
        );
        await tester.tap(find.text('List yours'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('List item'));
        await tester.pumpAndSettle();

        router.go('/impact');
        await tester.pumpAndSettle();
        expect(find.byType(ImpactScreen), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('impact-total'))).data,
          '1',
        );
        expect(find.byKey(const ValueKey('tier-give')), findsOneWidget);
        // Only Give was counted: the Toss tile reads zero.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('tier-toss')),
            matching: find.text('0'),
          ),
          findsOneWidget,
        );
      });
    });

    testWidgets('an empty title cannot be submitted', (tester) async {
      final h = _Harness();
      await _show(tester, h.formApp(_cableScan));

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      final button = tester.widget<PebbleButton>(
        find.widgetWithText(PebbleButton, 'List item'),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('attaches a picked photo', (tester) async {
      final h = _Harness(photo: _jpeg());
      await _show(tester, h.formApp(_cableScan));

      await tester.tap(find.text('Add a photo (optional)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose from library'));
      await tester.pumpAndSettle();
      expect(h.picker.requested, [PhotoSource.gallery]);
      expect(find.text('Add a photo (optional)'), findsNothing);

      await tester.tap(find.text('List item'));
      await tester.pumpAndSettle();

      expect(h.store.uploads, hasLength(1));
      expect(
        h.store.inserts.single.photoUrl,
        startsWith('https://photos.test'),
      );
      expect(find.text('Listed'), findsOneWidget);
    });

    testWidgets('lists without the photo when the upload fails', (
      tester,
    ) async {
      final h = _Harness(photo: _jpeg());
      h.store.failUpload = true;
      await _show(tester, h.formApp(_cableScan));

      await tester.tap(find.text('Add a photo (optional)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take a photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('List item'));
      await tester.pumpAndSettle();

      expect(h.store.inserts.single.photoUrl, isNull);
      expect(find.text('Listed without the photo.'), findsOneWidget);
    });

    testWidgets('a picker failure is reported and does not block listing', (
      tester,
    ) async {
      final h = _Harness(pickerThrows: true);
      await _show(tester, h.formApp(_cableScan));

      await tester.tap(find.text('Add a photo (optional)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take a photo'));
      await tester.pumpAndSettle();

      expect(find.text("Couldn't open the camera."), findsOneWidget);
      expect(find.text('Add a photo (optional)'), findsOneWidget);
      expect(
        tester
            .widget<PebbleButton>(
              find.widgetWithText(PebbleButton, 'List item'),
            )
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('a store failure shows the friendly error and stays', (
      tester,
    ) async {
      final h = _Harness();
      h.store.failInsert = true;
      await _show(tester, h.formApp(_cableScan));

      await tester.tap(find.text('List item'));
      await tester.pumpAndSettle();

      expect(find.text(_friendly), findsOneWidget);
      expect(find.text('List an item'), findsOneWidget);
      // Can retry.
      expect(
        tester
            .widget<PebbleButton>(
              find.widgetWithText(PebbleButton, 'List item'),
            )
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('fits 320 wide with a long category name', (tester) async {
      final h = _Harness(location: _fallback);
      await _show(
        tester,
        h.formApp(
          const ScanResult(
            itemName: 'Phone',
            kind: ItemKind.object,
            categoryId: 'ewaste_small',
            confidence: 0.9,
            condition: Condition.good,
            daysLeft: null,
            reusable: true,
          ),
        ),
        width: 320,
        height: 640,
      );
      expect(tester.takeException(), isNull);
    });
  });
}

class _InvalidListingRepo extends ListingRepo {
  _InvalidListingRepo(super.store);

  @override
  Future<CreateOutcome> create({
    required String deviceId,
    required String title,
    required String categoryId,
    required double lat,
    required double lng,
    Uint8List? photo,
  }) async => throw const InvalidListing('Add a title for your item.');
}

/// Holds every [log] open until the gate completes.
class _GatedDiversionRepo extends InMemoryDiversionRepo {
  _GatedDiversionRepo(this.gate);

  final Future<void> gate;

  @override
  Future<void> log({required Tier tier, required DisposalRule rule}) async {
    await gate;
    await super.log(tier: tier, rule: rule);
  }
}
