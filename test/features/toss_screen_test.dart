import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:second_look/app.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/features/toss/toss_screen.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/data/settings_repo.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/features/scan/scan_screen.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/theme/app_theme.dart';
import 'package:second_look/widgets/widgets.dart';

import '../support/fakes.dart';
import '../support/load_fonts.dart';

const _home = UserLocation(LatLng(42.35, -71.07), isFallback: false);
const _fallback = UserLocation(kFallbackLocation, isFallback: true);

DropOff _drop(
  String name,
  double meters, {
  String? address = '1 Main St',
  String source = 'OpenStreetMap',
  double lat = 42.351,
  double lng = -71.071,
}) => DropOff(
  name: name,
  lat: lat,
  lng: lng,
  address: address,
  distanceMeters: meters,
  source: source,
);

class _Harness {
  _Harness({
    List<DropOff> drops = const [],
    this.location = _home,
    Object? repoError,
    Completer<void>? gate,
    this.launchResult = true,
    this.launchThrows = false,
    this.ruleSource,
    this.settings = const AppSettings(),
  }) : repo = FakeDropOffRepo(drops, error: repoError, gate: gate);

  final FakeDropOffRepo repo;
  final InMemoryDiversionRepo diversions = InMemoryDiversionRepo();

  /// How many times the screen asked for the device location.
  int locationReads = 0;
  final UserLocation location;
  final List<Uri> launched = [];
  final bool launchResult;
  final bool launchThrows;

  /// When set, every rule's `source` is replaced with this string.
  final String? ruleSource;

  /// Settings the screen starts with.
  final AppSettings settings;

  RuleBook _rules() {
    final book = loadRuleBook();
    final override = ruleSource;
    if (override == null) return book;
    final decoded = jsonDecode(
      File('assets/disposal_rules.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    for (final r in decoded['rules'] as List) {
      (r as Map<String, dynamic>)['source'] = override;
    }
    return RuleBook.fromJson(jsonEncode(decoded));
  }

  List<Override> get overrides => [
    initialSettingsProvider.overrideWithValue(settings),
    diversionRepoProvider.overrideWithValue(diversions),
    cameraGatewayProvider.overrideWithValue(FakeCameraGateway()),
    scanCacheProvider.overrideWithValue(InMemoryScanCache()),
    ruleBookProvider.overrideWith((ref) => _rules()),
    dropOffRepoProvider.overrideWith((ref) => repo),
    locationProvider.overrideWith((ref) {
      locationReads++;
      return location;
    }),
    tileProviderFactoryProvider.overrideWithValue(BlankTileProvider.new),
    urlLauncherProvider.overrideWithValue((uri) async {
      launched.add(uri);
      if (launchThrows) throw StateError('no handler');
      return launchResult;
    }),
  ];

  Widget app(String ruleId, {Future<void> Function()? onDone}) {
    return ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: buildTheme(),
        home: TossScreen(ruleId: ruleId, onDone: onDone),
      ),
    );
  }
}

/// A text shown inside the confirmation toast (not the button of the same words).
Finder _toast(String text) =>
    find.descendant(of: find.byType(SnackBar), matching: find.text(text));

Future<void> _pump(
  WidgetTester tester,
  _Harness h,
  String ruleId, {
  Future<void> Function()? onDone,
  double height = 844,
}) async {
  tester.view.physicalSize = Size(390 * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  // A fresh tree, so a second _pump in one test gets its own provider state.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(h.app(ruleId, onDone: onDone));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('shows guidance and up to 5 drop-offs sorted nearest first', (
    tester,
  ) async {
    final drops = [
      _drop('Far place', 3000),
      _drop('Near place', 100),
      _drop('Mid place', 640),
      _drop('Fourth place', 1500),
      _drop('Fifth place', 2000),
      _drop('Sixth place', 4000),
    ];
    final h = _Harness(drops: drops);
    await _pump(tester, h, 'battery_lithium', height: 1600);

    final rule = loadRuleBook().byId('battery_lithium')!;
    expect(find.text(rule.name), findsWidgets);
    expect(find.text(rule.hazard), findsOneWidget);
    expect(find.text("Don't put it in the bin"), findsOneWidget);
    expect(h.repo.calls.single.key, 'battery_lithium');
    expect(h.repo.calls.single.lat, _home.point.latitude);

    // The nearest place is featured; the other four sit in "Also nearby",
    // nearest first. The sixth is never shown.
    expect(find.text('Nearest drop-off'), findsOneWidget);
    expect(find.text('Also nearby'), findsOneWidget);
    final names = [
      'Near place',
      'Mid place',
      'Fourth place',
      'Fifth place',
      'Far place',
    ];
    final ys = [for (final n in names) tester.getTopLeft(find.text(n)).dy];
    expect(ys.first, lessThan(ys[1]));
    expect(ys.skip(1), orderedEquals([...ys.skip(1)]..sort()));
    expect(find.text('Sixth place'), findsNothing);
    // One Directions button, for the nearest place.
    expect(find.text('Directions'), findsOneWidget);
    // 100 m -> 330 ft (imperial default), 640 m -> 0.4 mi.
    expect(find.text('330 ft'), findsOneWidget);
    expect(find.text('0.4 mi'), findsOneWidget);
    expect(find.byType(FlutterMap), findsOneWidget);
    // 5 drop-off pins plus the user.
    expect(find.byKey(const ValueKey('toss-pin')), findsNWidgets(5));
    expect(find.byKey(const ValueKey('toss-you')), findsOneWidget);
  });

  testWidgets('fallback location shows the near-Northeastern header', (
    tester,
  ) async {
    final h = _Harness(drops: [_drop('Spot', 300)], location: _fallback);
    await _pump(tester, h, 'battery_lithium');
    expect(
      find.text('Showing places near Northeastern. Location is off.'),
      findsOneWidget,
    );
    expect(h.repo.calls.single.lat, kFallbackLocation.latitude);
  });

  testWidgets('real location shows no fallback header', (tester) async {
    final h = _Harness(drops: [_drop('Spot', 300)]);
    await _pump(tester, h, 'battery_lithium');
    expect(
      find.textContaining('Showing places near Northeastern'),
      findsNothing,
    );
  });

  testWidgets('empty drop-off list shows the check-your-city card, not an '
      'empty map', (tester) async {
    final h = _Harness();
    await _pump(tester, h, 'paint_oil');

    expect(find.text('No drop-off found nearby'), findsOneWidget);
    expect(
      find.text(
        "Check your city's waste site for collection days and locations.",
      ),
      findsOneWidget,
    );
    expect(find.byType(FlutterMap), findsNothing);
    expect(find.text('Directions'), findsNothing);

    await tester.tap(find.text('Open city waste site'));
    await tester.pump();
    expect(
      h.launched.single.toString(),
      loadRuleBook().byId('paint_oil')!.source,
    );
  });

  testWidgets('repo error behaves like the empty state', (tester) async {
    final h = _Harness(repoError: StateError('boom'));
    await _pump(tester, h, 'paint_oil');
    expect(find.text('No drop-off found nearby'), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
  });

  testWidgets('loading shows a spinner until drop-offs arrive', (tester) async {
    final gate = Completer<void>();
    final h = _Harness(drops: [_drop('Spot', 300)], gate: gate);
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(h.app('battery_lithium'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Spot'), findsOneWidget);
  });

  testWidgets('directions button launches a maps url with the drop-off '
      'coordinates', (tester) async {
    final h = _Harness(
      drops: [_drop('Spot', 300, lat: 42.3601, lng: -71.0589)],
    );
    await _pump(tester, h, 'battery_lithium');
    await tester.tap(find.text('Directions'));
    await tester.pump();
    final url = h.launched.single.toString();
    expect(url, contains('google.com/maps'));
    expect(url, contains('42.3601'));
    expect(url, contains('-71.0589'));
  });

  test('directionsUri uses Apple Maps on iOS', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(
      directionsUri(42.5, -71.25).toString(),
      'https://maps.apple.com/?daddr=42.5,-71.25',
    );
  });

  test('directionsUri uses Google Maps elsewhere', () {
    expect(
      directionsUri(42.5, -71.25).toString(),
      'https://www.google.com/maps/dir/?api=1&destination=42.5,-71.25',
    );
  });

  test('formatDistance converts meters to miles or feet', () {
    expect(formatDistance(644), '0.4 mi');
    expect(formatDistance(1900 * 1609.344 / 1000), '1.9 mi');
    expect(formatDistance(30), '98 ft');
    expect(formatDistance(160), '525 ft');
  });

  test('formatDistance boundaries and bad input', () {
    expect(formatDistance(0), '0 ft');
    expect(formatDistance(160), '525 ft'); // just under 0.1 mi (160.93 m)
    expect(formatDistance(161), '0.1 mi');
    expect(formatDistance(1609), '1.0 mi');
    expect(formatDistance(-50), '0 ft');
    expect(formatDistance(double.nan), '—');
    expect(formatDistance(double.infinity), '—');
    expect(formatDistance(double.negativeInfinity), '—');
  });

  testWidgets('subtitle falls back to the source host without an address', (
    tester,
  ) async {
    final h = _Harness(
      drops: [
        _drop(
          'Seeded site',
          300,
          address: null,
          source: 'https://www.boston.gov/some/page',
        ),
      ],
    );
    await _pump(tester, h, 'battery_lithium');
    expect(find.text('www.boston.gov'), findsOneWidget);
  });

  testWidgets('nearbyCaveat banner shows for sharps and not for a rule '
      'without one', (tester) async {
    final caveat = loadRuleBook().byId('sharps')!.nearbyCaveat!;
    final h = _Harness(drops: [_drop('Spot', 300)]);
    await _pump(tester, h, 'sharps');
    expect(find.text(caveat), findsOneWidget);

    final h2 = _Harness(drops: [_drop('Spot', 300)]);
    await _pump(tester, h2, 'battery_lithium');
    expect(find.text(caveat), findsNothing);
    expect(find.byKey(const ValueKey('toss-caveat')), findsNothing);
  });

  testWidgets('unknown rule id shows a plain page with a back button', (
    tester,
  ) async {
    final h = _Harness(drops: [_drop('Spot', 300)]);
    await _pump(tester, h, 'no_such_rule');
    expect(find.text("We don't have rules for this item yet"), findsOneWidget);
    expect(find.byType(PebbleBackButton), findsOneWidget);
    expect(h.repo.calls, isEmpty);
  });

  testWidgets('mark done calls onDone then shows the toast', (tester) async {
    var done = 0;
    final h = _Harness(drops: [_drop('Spot', 300)]);
    await _pump(tester, h, 'battery_lithium', onDone: () async => done++);
    await tester.tap(find.text('I dropped it off'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(done, 1);
    expect(_toast('I dropped it off'), findsOneWidget);
  });

  testWidgets('mark done without onDone does not crash and still toasts', (
    tester,
  ) async {
    final h = _Harness(drops: [_drop('Spot', 300)]);
    await _pump(tester, h, 'battery_lithium');
    await tester.tap(find.text('I dropped it off'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_toast('I dropped it off'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long text wraps without overflow at 320 wide', (tester) async {
    final h = _Harness(
      drops: [
        _drop(
          'A very long drop-off name that keeps going and going '
          'well beyond one line of text',
          300,
          address: 'An equally long street address, Suite 400, Boston, MA',
        ),
      ],
    );
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(h.app('battery_lithium'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final tip = splitFirstSentence(
      loadRuleBook().byId('battery_lithium')!.guidance,
    );
    expect(find.text(tip.first), findsOneWidget);
    expect(find.text('Directions'), findsOneWidget);
  });

  testWidgets('router /toss route builds TossScreen from the rule param', (
    tester,
  ) async {
    final h = _Harness(drops: [_drop('Spot', 300)]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ruleBookProvider.overrideWith((ref) => loadRuleBook()),
          dropOffRepoProvider.overrideWith((ref) => h.repo),
          locationProvider.overrideWith((ref) => _home),
          tileProviderFactoryProvider.overrideWithValue(BlankTileProvider.new),
          routerProvider.overrideWith((ref) {
            final r = buildRouter(initialLocation: '/toss?rule=sharps');
            ref.onDispose(r.dispose);
            return r;
          }),
        ],
        child: const SecondLookApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TossScreen), findsOneWidget);
    expect(h.repo.calls.single.key, 'sharps');
  });

  group('launch failures', () {
    testWidgets('directions: launcher returning false shows the toast', (
      tester,
    ) async {
      final h = _Harness(drops: [_drop('Spot', 300)], launchResult: false);
      await _pump(tester, h, 'battery_lithium');
      await tester.tap(find.text('Directions'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(h.launched, hasLength(1));
      expect(find.text("Couldn't open that link"), findsOneWidget);
    });

    testWidgets('directions: launcher throwing shows the toast', (
      tester,
    ) async {
      final h = _Harness(drops: [_drop('Spot', 300)], launchThrows: true);
      await _pump(tester, h, 'battery_lithium');
      await tester.tap(find.text('Directions'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text("Couldn't open that link"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('city site: launcher returning false shows the toast', (
      tester,
    ) async {
      final h = _Harness(launchResult: false);
      await _pump(tester, h, 'paint_oil');
      await tester.tap(find.text('Open city waste site'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text("Couldn't open that link"), findsOneWidget);
    });

    testWidgets('city site: launcher throwing shows the toast', (tester) async {
      final h = _Harness(launchThrows: true);
      await _pump(tester, h, 'paint_oil');
      await tester.tap(find.text('Open city waste site'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text("Couldn't open that link"), findsOneWidget);
    });

    testWidgets('city site: unparseable source url shows the toast, no throw', (
      tester,
    ) async {
      final h = _Harness(ruleSource: 'http://[bad');
      await _pump(tester, h, 'paint_oil');
      await tester.tap(find.text('Open city waste site'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(h.launched, isEmpty);
      expect(find.text("Couldn't open that link"), findsOneWidget);
    });

    testWidgets('successful launch shows no toast', (tester) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      await _pump(tester, h, 'battery_lithium');
      await tester.tap(find.text('Directions'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text("Couldn't open that link"), findsNothing);
    });
  });

  group('mark done', () {
    /// Base -> Underlay -> TossScreen on a plain Navigator.
    Future<_Harness> pushed(
      WidgetTester tester, {
      required Future<void> Function() onDone,
    }) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      final navKey = GlobalKey<NavigatorState>();
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: h.overrides,
          child: MaterialApp(
            navigatorKey: navKey,
            theme: buildTheme(),
            home: const Scaffold(body: Text('Base page')),
          ),
        ),
      );
      navKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Underlay page')),
        ),
      );
      await tester.pumpAndSettle();
      navKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => TossScreen(ruleId: 'battery_lithium', onDone: onDone),
        ),
      );
      await tester.pumpAndSettle();
      return h;
    }

    testWidgets('pops the pushed route after a successful done', (
      tester,
    ) async {
      await pushed(tester, onDone: () async {});
      await tester.tap(find.text('I dropped it off'));
      await tester.pumpAndSettle();
      expect(find.byType(TossScreen), findsNothing);
      expect(find.text('Underlay page'), findsOneWidget);
      expect(_toast('I dropped it off'), findsOneWidget);
    });

    testWidgets('Back while onDone runs does not pop the screen underneath', (
      tester,
    ) async {
      final gate = Completer<void>();
      await pushed(tester, onDone: () => gate.future);
      await tester.tap(find.text('I dropped it off'));
      await tester.pump();
      await tester.tap(find.byType(PebbleBackButton));
      await tester.pumpAndSettle();
      expect(find.text('Underlay page'), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Underlay page'), findsOneWidget);
      expect(find.text('Base page'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('onDone throwing: error toast, no pop, button re-enabled', (
      tester,
    ) async {
      var calls = 0;
      await pushed(
        tester,
        onDone: () async {
          calls++;
          throw StateError('db down');
        },
      );
      await tester.tap(find.text('I dropped it off'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't save that. Try again."), findsOneWidget);
      expect(_toast('I dropped it off'), findsNothing);
      expect(find.byType(TossScreen), findsOneWidget);
      final button = tester.widget<PebbleButton>(
        find.widgetWithText(PebbleButton, 'I dropped it off'),
      );
      expect(button.onPressed, isNotNull);
      expect(button.loading, isFalse);

      await tester.tap(find.text('I dropped it off'));
      await tester.pumpAndSettle();
      expect(calls, 2);
    });

    testWidgets('double tap calls onDone once', (tester) async {
      final gate = Completer<void>();
      var calls = 0;
      final h = _Harness(drops: [_drop('Spot', 300)]);
      await _pump(
        tester,
        h,
        'battery_lithium',
        onDone: () {
          calls++;
          return gate.future;
        },
      );
      await tester.tap(find.text('I dropped it off'));
      await tester.pump();
      // The label is replaced by a spinner while it runs.
      final done = find.descendant(
        of: find.byType(MarkDoneButton),
        matching: find.byType(PebbleButton),
      );
      await tester.tap(done, warnIfMissed: false);
      await tester.pump();
      expect(calls, 1);
      expect(tester.widget<PebbleButton>(done).loading, isTrue);
      gate.complete();
      await tester.pumpAndSettle();
      expect(calls, 1);
    });
  });

  group('back navigation (go_router)', () {
    Future<GoRouter> routed(
      WidgetTester tester,
      _Harness h, {
      required String initial,
    }) async {
      final router = GoRouter(
        initialLocation: initial,
        routes: [
          GoRoute(
            path: '/scan',
            builder: (_, _) => const Scaffold(body: Text('Scan page')),
          ),
          GoRoute(
            path: '/toss',
            builder: (_, state) => TossScreen(
              ruleId: state.uri.queryParameters['rule'] ?? '',
              onDone: () async {},
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: h.overrides,
          child: MaterialApp.router(theme: buildTheme(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('Back with no history goes to /scan', (tester) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      await routed(tester, h, initial: '/toss?rule=battery_lithium');
      expect(find.byType(TossScreen), findsOneWidget);
      await tester.tap(find.byType(PebbleBackButton));
      await tester.pumpAndSettle();
      expect(find.text('Scan page'), findsOneWidget);
      expect(find.byType(TossScreen), findsNothing);
    });

    testWidgets('Back with history pops', (tester) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      final router = await routed(tester, h, initial: '/scan');
      router.push('/toss?rule=battery_lithium');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PebbleBackButton));
      await tester.pumpAndSettle();
      expect(find.text('Scan page'), findsOneWidget);
      expect(router.canPop(), isFalse);
    });

    testWidgets('I dropped it off with no history goes to /scan', (
      tester,
    ) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      await routed(tester, h, initial: '/toss?rule=battery_lithium');
      await tester.tap(find.text('I dropped it off'));
      await tester.pumpAndSettle();
      expect(find.text('Scan page'), findsOneWidget);
    });
  });

  testWidgets('directions button is labelled with the place name and the map '
      'is decorative', (tester) async {
    final handle = tester.ensureSemantics();
    final h = _Harness(
      drops: [_drop('Best Buy', 300), _drop('City site', 900)],
    );
    await _pump(tester, h, 'battery_lithium', height: 1400);
    String label() => tester
        .getSemantics(find.widgetWithText(PebbleButton, 'Directions'))
        .label;
    expect(label(), 'Directions to Best Buy');
    final exclude = tester.widget<ExcludeSemantics>(
      find
          .ancestor(
            of: find.byType(FlutterMap),
            matching: find.byType(ExcludeSemantics),
          )
          .first,
    );
    expect(exclude.excluding, isTrue);
    // The other place is a labelled button in "Also nearby"; picking it makes
    // it the one with the Directions button.
    expect(find.bySemanticsLabel(RegExp('Show City site')), findsOneWidget);
    await tester.tap(find.text('City site'));
    await tester.pumpAndSettle();
    expect(label(), 'Directions to City site');
    expect(find.text('Nearest drop-off'), findsNothing);
    // Still tappable through the labelled wrapper.
    await tester.tap(find.text('Directions'));
    await tester.pump();
    expect(h.launched, hasLength(1));
    handle.dispose();
  });

  testWidgets('drop-off at the exact user position renders the map without '
      'error', (tester) async {
    final h = _Harness(
      drops: [
        _drop(
          'Right here',
          0,
          lat: _home.point.latitude,
          lng: _home.point.longitude,
        ),
      ],
    );
    await _pump(tester, h, 'battery_lithium');
    expect(tester.takeException(), isNull);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.text('Right here'), findsOneWidget);
    expect(find.text('0 ft'), findsOneWidget);
  });

  testWidgets('nearbyCaveat also shows in the empty and error states', (
    tester,
  ) async {
    final caveat = loadRuleBook().byId('sharps')!.nearbyCaveat!;
    await _pump(tester, _Harness(), 'sharps');
    expect(find.text(caveat), findsOneWidget);
    expect(find.text('No drop-off found nearby'), findsOneWidget);

    await _pump(tester, _Harness(repoError: StateError('boom')), 'sharps');
    expect(find.text(caveat), findsOneWidget);
    expect(find.text('No drop-off found nearby'), findsOneWidget);

    // A rule without a caveat shows none in the empty state.
    await _pump(tester, _Harness(), 'paint_oil');
    expect(find.byKey(const ValueKey('toss-caveat')), findsNothing);
  });

  group('rules without a drop-off concept (empty osmFilter)', () {
    testWidgets('skip the places section: no location, no map, no empty card', (
      tester,
    ) async {
      final h = _Harness(drops: [_drop('Should not show', 100)]);
      await _pump(tester, h, 'glass_container');

      final rule = loadRuleBook().byId('glass_container')!;
      expect(rule.osmFilter, isEmpty);
      expect(
        find.text(splitFirstSentence(rule.guidance).first),
        findsOneWidget,
      );
      expect(find.text('How to sort it at home'), findsOneWidget);
      expect(find.text('No drop-off found nearby'), findsNothing);
      expect(find.text('Open city waste site'), findsNothing);
      expect(find.byType(FlutterMap), findsNothing);
      expect(find.text('Should not show'), findsNothing);
      expect(find.byType(LoadingRow), findsNothing);
      expect(h.repo.calls, isEmpty);
      expect(h.locationReads, 0);
      // Recycling is a real diversion: its own completion button.
      expect(find.text('I sorted it'), findsOneWidget);
      expect(find.text('I dropped it off'), findsNothing);
      expect(find.text('Got it'), findsNothing);
    });

    testWidgets('a rule with an osmFilter still asks for places', (
      tester,
    ) async {
      final h = _Harness(drops: [_drop('Spot', 100)]);
      await _pump(tester, h, 'battery_lithium');
      expect(h.repo.calls, hasLength(1));
      expect(h.locationReads, 1);
    });
  });

  group('trash-bound rules (divertsFromTrash: false)', () {
    testWidgets('footer reads Got it, not a completion button', (tester) async {
      final h = _Harness();
      await _pump(tester, h, 'battery_alkaline');
      expect(
        loadRuleBook().byId('battery_alkaline')!.divertsFromTrash,
        isFalse,
      );
      expect(find.text('Got it'), findsOneWidget);
      expect(find.text('I dropped it off'), findsNothing);
      expect(find.text('I sorted it'), findsNothing);
    });

    testWidgets('Got it logs nothing and shows no confirmation toast', (
      tester,
    ) async {
      final h = _Harness();
      await _pump(tester, h, 'battery_alkaline');
      await tester.tap(find.text('Got it'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(h.diversions.logged, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Got it ignores an injected onDone and leaves the screen', (
      tester,
    ) async {
      var done = 0;
      final h = _Harness();
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: h.overrides,
          child: MaterialApp(
            navigatorKey: navKey,
            theme: buildTheme(),
            home: const Scaffold(body: Text('Underlay page')),
          ),
        ),
      );
      navKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              TossScreen(ruleId: 'hangers', onDone: () async => done++),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(done, 0);
      expect(find.byType(TossScreen), findsNothing);
      expect(find.text('Underlay page'), findsOneWidget);
    });

    testWidgets('a diverting Toss still logs one TOSS diversion', (
      tester,
    ) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      await _pump(tester, h, 'battery_lithium');
      await tester.tap(find.text('I dropped it off'));
      await tester.pumpAndSettle();
      expect(h.diversions.logged.map((e) => (e.tier, e.rule.id)), [
        (Tier.toss, 'battery_lithium'),
      ]);
    });

    testWidgets('cooking oil (guidance allows a drop-off) still counts: places '
        'and I dropped it off', (tester) async {
      final h = _Harness(drops: [_drop('Oil depot', 300)]);
      await _pump(tester, h, 'cooking_oil');
      expect(find.text('I dropped it off'), findsOneWidget);
      expect(find.text('Got it'), findsNothing);
      expect(find.text('Oil depot'), findsOneWidget);
    });
  });

  group('Completion goes to the Scan tab root', () {
    testWidgets('from /scan -> /result -> /toss, Result is gone too', (
      tester,
    ) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      final router = buildRouter(initialLocation: '/scan');
      addTearDown(router.dispose);
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: h.overrides,
          child: MaterialApp.router(theme: buildTheme(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      router.push('/result');
      await tester.pumpAndSettle();
      router.push('/toss?rule=battery_lithium');
      await tester.pumpAndSettle();

      await tester.tap(find.text('I dropped it off'));
      await tester.pumpAndSettle();

      expect(find.byType(TossScreen), findsNothing);
      expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
      expect(router.canPop(), isFalse);
      expect(h.diversions.logged, hasLength(1));
    });

    testWidgets('Got it also lands on the Scan root', (tester) async {
      final h = _Harness();
      final router = buildRouter(initialLocation: '/scan');
      addTearDown(router.dispose);
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: h.overrides,
          child: MaterialApp.router(theme: buildTheme(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      router.push('/result');
      await tester.pumpAndSettle();
      router.push('/toss?rule=battery_alkaline');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();

      expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
      expect(router.canPop(), isFalse);
      expect(h.diversions.logged, isEmpty);
    });
  });

  group('splitFirstSentence', () {
    test('splits after the first sentence', () {
      final t = splitFirstSentence(
        'Do not put these in trash. MassDEP says to tape the terminals.',
      );
      expect(t.first, 'Do not put these in trash.');
      expect(t.rest, 'MassDEP says to tape the terminals.');
    });

    test('a single sentence has no rest', () {
      final t = splitFirstSentence('Put it in the blue bin.');
      expect(t.first, 'Put it in the blue bin.');
      expect(t.rest, isEmpty);
    });

    test('abbreviations and dates do not end the sentence', () {
      final t = splitFirstSentence(
        'Take it to a depot, e.g. a retailer, by Nov. 1, 2022. Then relax.',
      );
      expect(t.first, startsWith('Take it to a depot, e.g. a retailer'));
      expect(t.rest, 'Then relax.');
      final us = splitFirstSentence('Ask the U.S. EPA. Then call 311.');
      expect(us.first, 'Ask the U.S. EPA.');
    });

    test('every rule gives a non-empty tip', () {
      for (final r in loadRuleBook().all) {
        expect(splitFirstSentence(r.guidance).first, isNotEmpty, reason: r.id);
      }
    });
  });

  group('Good to know tip', () {
    testWidgets('shows the first sentence; the rest is behind More details', (
      tester,
    ) async {
      final rule = loadRuleBook().byId('battery_lithium')!;
      final tip = splitFirstSentence(rule.guidance);
      expect(tip.rest, isNotEmpty);
      final h = _Harness(drops: [_drop('Spot', 300)]);
      await _pump(tester, h, 'battery_lithium', height: 1400);

      expect(find.text('Good to know'), findsOneWidget);
      expect(find.text(tip.first), findsOneWidget);
      expect(find.text(tip.rest), findsNothing);

      await tester.tap(find.text('More details'));
      await tester.pumpAndSettle();
      expect(find.text(tip.rest), findsOneWidget);
      expect(find.text('Hide details'), findsOneWidget);

      await tester.tap(find.text('Hide details'));
      await tester.pumpAndSettle();
      expect(find.text(tip.rest), findsNothing);
    });
  });

  group('hazard wording', () {
    testWidgets('only hazardous rules say not to bin it', (tester) async {
      await _pump(
        tester,
        _Harness(drops: [_drop('Spot', 300)]),
        'battery_lithium',
      );
      expect(find.text("Don't put it in the bin"), findsOneWidget);

      await _pump(tester, _Harness(drops: [_drop('Spot', 300)]), 'textile');
      expect(find.text("Don't put it in the bin"), findsNothing);

      await _pump(tester, _Harness(), 'glass_container');
      expect(find.text("Don't put it in the bin"), findsNothing);

      await _pump(tester, _Harness(), 'battery_alkaline');
      expect(find.text("Don't put it in the bin"), findsNothing);
    });

    testWidgets('the extra reminder follows the setting, the core line does '
        'not', (tester) async {
      final rule = loadRuleBook().byId('battery_lithium')!;
      await _pump(
        tester,
        _Harness(drops: [_drop('Spot', 300)]),
        'battery_lithium',
      );
      expect(find.text(rule.hazard), findsOneWidget);

      await _pump(
        tester,
        _Harness(
          drops: [_drop('Spot', 300)],
          settings: const AppSettings(showHazardNudges: false),
        ),
        'battery_lithium',
      );
      expect(find.text(rule.hazard), findsNothing);
      expect(find.text("Don't put it in the bin"), findsOneWidget);
    });
  });

  group('settings', () {
    testWidgets('distances follow the unit setting', (tester) async {
      final h = _Harness(
        drops: [_drop('Near', 640), _drop('Far', 1130)],
        settings: const AppSettings(units: DistanceUnit.metric),
      );
      await _pump(tester, h, 'battery_lithium');
      expect(find.text('640 m'), findsOneWidget);
      expect(find.text('1.1 km'), findsOneWidget);
      expect(find.textContaining(' mi'), findsNothing);
    });

    testWidgets('shows the search radius in the chosen unit', (tester) async {
      await _pump(tester, _Harness(drops: [_drop('Spot', 300)]), 'sharps');
      expect(find.text('Within 6 mi'), findsOneWidget);

      await _pump(
        tester,
        _Harness(
          drops: [_drop('Spot', 300)],
          settings: const AppSettings(
            searchRadiusKm: 25,
            units: DistanceUnit.metric,
          ),
        ),
        'sharps',
      );
      expect(find.text('Within 25 km'), findsOneWidget);
    });

    testWidgets('the empty state names the radius that was searched', (
      tester,
    ) async {
      await _pump(
        tester,
        _Harness(settings: const AppSettings(searchRadiusKm: 5)),
        'paint_oil',
      );
      expect(find.text('We looked within 3 mi.'), findsOneWidget);
    });

    testWidgets('changing the radius searches again', (tester) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      await _pump(tester, h, 'battery_lithium');
      expect(h.repo.calls, hasLength(1));
      expect(find.text('Within 6 mi'), findsOneWidget);

      ProviderScope.containerOf(tester.element(find.byType(TossScreen)))
          .read(settingsProvider.notifier)
          .setRadius(2);
      await tester.pumpAndSettle();
      expect(h.repo.calls, hasLength(2));
      expect(find.text('Within 1 mi'), findsOneWidget);
    });

    testWidgets('no walking time is shown', (tester) async {
      await _pump(
        tester,
        _Harness(drops: [_drop('Spot', 300)]),
        'battery_lithium',
      );
      expect(find.textContaining('min walk'), findsNothing);
      expect(find.textContaining(' min'), findsNothing);
    });
  });

  group('layouts', () {
    testWidgets('sorting at home: card, no map, I sorted it logs a diversion', (
      tester,
    ) async {
      final h = _Harness();
      await _pump(tester, h, 'glass_container');
      expect(find.text('How to sort it at home'), findsOneWidget);
      expect(find.text('This one can go in the trash'), findsNothing);
      expect(find.byType(FlutterMap), findsNothing);
      expect(find.text('Directions'), findsNothing);
      await tester.tap(find.text('I sorted it'));
      await tester.pumpAndSettle();
      expect(h.diversions.logged.map((e) => (e.tier, e.rule.id)), [
        (Tier.toss, 'glass_container'),
      ]);
    });

    testWidgets('trash is fine: calm card, no map, nothing logged', (
      tester,
    ) async {
      final h = _Harness();
      await _pump(tester, h, 'battery_alkaline');
      expect(find.text('This one can go in the trash'), findsOneWidget);
      expect(find.text('How to sort it at home'), findsNothing);
      expect(find.byType(FlutterMap), findsNothing);
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(h.diversions.logged, isEmpty);
    });

    testWidgets('layouts hold up at 320x568 with large text', (tester) async {
      for (final id in ['battery_lithium', 'glass_container', 'hangers']) {
        final h = _Harness(
          drops: [
            _drop('A drop-off with a rather long name indeed', 300),
            _drop('Second', 500),
            _drop('Third', 700),
          ],
        );
        tester.view.physicalSize = const Size(320 * 3, 568 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: h.overrides,
            child: MaterialApp(
              theme: buildTheme(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: TossScreen(ruleId: id),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: id);
        expect(find.byType(MarkDoneButton), findsOneWidget, reason: id);
      }
    });
  });

  group('haptics', () {
    final calls = <String>[];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'HapticFeedback.vibrate') {
              calls.add(call.arguments as String);
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    testWidgets('a completed drop-off taps then confirms', (tester) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      await _pump(tester, h, 'textile', onDone: () async {});
      await tester.tap(find.text('I dropped it off'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(calls, [
        'HapticFeedbackType.selectionClick',
        'HapticFeedbackType.mediumImpact',
      ]);
    });

    testWidgets('hazardous items get a tap but no success buzz', (
      tester,
    ) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      await _pump(tester, h, 'battery_lithium', onDone: () async {});
      await tester.tap(find.text('I dropped it off'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(calls, ['HapticFeedbackType.selectionClick']);
    });

    testWidgets('Directions taps; haptics off means silence', (tester) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      await _pump(tester, h, 'textile');
      await tester.tap(find.text('Directions'));
      await tester.pump();
      expect(calls, ['HapticFeedbackType.selectionClick']);

      calls.clear();
      final off = _Harness(
        drops: [_drop('Spot', 300)],
        settings: const AppSettings(haptics: false),
      );
      await _pump(tester, off, 'textile', onDone: () async {});
      await tester.tap(find.text('Directions'));
      await tester.tap(find.text('I dropped it off'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(calls, isEmpty);
    });
  });
}
