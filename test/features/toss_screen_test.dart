import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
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
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/features/scan/scan_screen.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/theme/app_theme.dart';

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
    expect(find.text(rule.guidance), findsOneWidget);
    expect(find.text(rule.hazard), findsOneWidget);
    expect(find.text('Hazardous'), findsOneWidget);
    expect(h.repo.calls.single.key, 'battery_lithium');
    expect(h.repo.calls.single.lat, _home.point.latitude);

    final names = [
      'Near place',
      'Mid place',
      'Fourth place',
      'Fifth place',
      'Far place',
    ];
    final ys = [
      for (final n in names) tester.getTopLeft(find.text(n)).dy,
    ];
    expect(ys, orderedEquals([...ys]..sort()));
    expect(find.text('Sixth place'), findsNothing);
    expect(find.text('Directions'), findsNWidgets(5));
    // 100 m -> feet, 640 m -> 0.4 mi.
    expect(find.text('328 ft'), findsOneWidget);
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
    expect(find.textContaining('Showing places near Northeastern'),
        findsNothing);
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
    expect(h.launched.single.toString(),
        loadRuleBook().byId('paint_oil')!.source);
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
    final h = _Harness(drops: [_drop('Spot', 300, lat: 42.3601, lng: -71.0589)]);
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
    expect(directionsUri(42.5, -71.25).toString(),
        'https://maps.apple.com/?daddr=42.5,-71.25');
  });

  test('directionsUri uses Google Maps elsewhere', () {
    expect(directionsUri(42.5, -71.25).toString(),
        'https://www.google.com/maps/dir/?api=1&destination=42.5,-71.25');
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
    final h = _Harness(drops: [
      _drop('Seeded site', 300,
          address: null, source: 'https://www.boston.gov/some/page'),
    ]);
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
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(h.repo.calls, isEmpty);
  });

  testWidgets('mark done calls onDone then shows the toast', (tester) async {
    var done = 0;
    final h = _Harness(drops: [_drop('Spot', 300)]);
    await _pump(tester, h, 'battery_lithium', onDone: () async => done++);
    await tester.tap(find.text('Mark done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(done, 1);
    expect(find.text('Marked done'), findsOneWidget);
  });

  testWidgets('mark done without onDone does not crash and still toasts', (
    tester,
  ) async {
    final h = _Harness(drops: [_drop('Spot', 300)]);
    await _pump(tester, h, 'battery_lithium');
    await tester.tap(find.text('Mark done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Marked done'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long text wraps without overflow at 320 wide', (tester) async {
    final h = _Harness(drops: [
      _drop('A very long drop-off name that keeps going and going '
          'well beyond one line of text', 300,
          address: 'An equally long street address, Suite 400, Boston, MA'),
    ]);
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(h.app('battery_lithium'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(loadRuleBook().byId('battery_lithium')!.guidance),
        findsOneWidget);
  });

  testWidgets('router /toss route builds TossScreen from the rule param', (
    tester,
  ) async {
    final h = _Harness(drops: [_drop('Spot', 300)]);
    await tester.pumpWidget(ProviderScope(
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
    ));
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

    testWidgets('directions: launcher throwing shows the toast', (tester) async {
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
      await tester.pumpWidget(ProviderScope(
        overrides: h.overrides,
        child: MaterialApp(
          navigatorKey: navKey,
          theme: buildTheme(),
          home: const Scaffold(body: Text('Base page')),
        ),
      ));
      navKey.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Underlay page')),
      ));
      await tester.pumpAndSettle();
      navKey.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => TossScreen(ruleId: 'battery_lithium', onDone: onDone),
      ));
      await tester.pumpAndSettle();
      return h;
    }

    testWidgets('pops the pushed route after a successful done', (
      tester,
    ) async {
      await pushed(tester, onDone: () async {});
      await tester.tap(find.text('Mark done'));
      await tester.pumpAndSettle();
      expect(find.byType(TossScreen), findsNothing);
      expect(find.text('Underlay page'), findsOneWidget);
      expect(find.text('Marked done'), findsOneWidget);
    });

    testWidgets('Back while onDone runs does not pop the screen underneath', (
      tester,
    ) async {
      final gate = Completer<void>();
      await pushed(tester, onDone: () => gate.future);
      await tester.tap(find.text('Mark done'));
      await tester.pump();
      await tester.tap(find.byTooltip('Back'));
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
      await pushed(tester, onDone: () async {
        calls++;
        throw StateError('db down');
      });
      await tester.tap(find.text('Mark done'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't save that. Try again."), findsOneWidget);
      expect(find.text('Marked done'), findsNothing);
      expect(find.byType(TossScreen), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Mark done'),
      );
      expect(button.onPressed, isNotNull);

      await tester.tap(find.text('Mark done'));
      await tester.pumpAndSettle();
      expect(calls, 2);
    });

    testWidgets('double tap calls onDone once', (tester) async {
      final gate = Completer<void>();
      var calls = 0;
      final h = _Harness(drops: [_drop('Spot', 300)]);
      await _pump(tester, h, 'battery_lithium', onDone: () {
        calls++;
        return gate.future;
      });
      await tester.tap(find.text('Mark done'));
      await tester.pump();
      await tester.tap(find.text('Mark done'), warnIfMissed: false);
      await tester.pump();
      expect(calls, 1);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Mark done'))
            .onPressed,
        isNull,
      );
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
      await tester.pumpWidget(ProviderScope(
        overrides: h.overrides,
        child: MaterialApp.router(theme: buildTheme(), routerConfig: router),
      ));
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('Back with no history goes to /scan', (tester) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      await routed(tester, h, initial: '/toss?rule=battery_lithium');
      expect(find.byType(TossScreen), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Scan page'), findsOneWidget);
      expect(find.byType(TossScreen), findsNothing);
    });

    testWidgets('Back with history pops', (tester) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      final router = await routed(tester, h, initial: '/scan');
      router.push('/toss?rule=battery_lithium');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Scan page'), findsOneWidget);
      expect(router.canPop(), isFalse);
    });

    testWidgets('Mark done with no history goes to /scan', (tester) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      await routed(tester, h, initial: '/toss?rule=battery_lithium');
      await tester.tap(find.text('Mark done'));
      await tester.pumpAndSettle();
      expect(find.text('Scan page'), findsOneWidget);
    });
  });

  testWidgets('directions button is labelled with the place name and the map '
      'is decorative', (tester) async {
    final handle = tester.ensureSemantics();
    final h = _Harness(drops: [_drop('Best Buy', 300), _drop('City site', 900)]);
    await _pump(tester, h, 'battery_lithium');
    final labels = [
      for (var i = 0; i < 2; i++)
        tester
            .getSemantics(
              find.ancestor(
                of: find.text('Directions').at(i),
                matching: find.byType(OutlinedButton),
              ),
            )
            .label,
    ];
    expect(labels, ['Directions to Best Buy', 'Directions to City site']);
    final exclude = tester.widget<ExcludeSemantics>(
      find
          .ancestor(
            of: find.byType(FlutterMap),
            matching: find.byType(ExcludeSemantics),
          )
          .first,
    );
    expect(exclude.excluding, isTrue);
    // Still tappable through the labelled wrapper.
    await tester.tap(find.text('Directions').first);
    await tester.pump();
    expect(h.launched, hasLength(1));
    handle.dispose();
  });

  testWidgets('drop-off at the exact user position renders the map without '
      'error', (tester) async {
    final h = _Harness(drops: [
      _drop('Right here', 0,
          lat: _home.point.latitude, lng: _home.point.longitude),
    ]);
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
    testWidgets('skip the places section: no location, no map, no empty card',
        (tester) async {
      final h = _Harness(drops: [_drop('Should not show', 100)]);
      await _pump(tester, h, 'glass_container');

      final rule = loadRuleBook().byId('glass_container')!;
      expect(rule.osmFilter, isEmpty);
      expect(find.text(rule.guidance), findsOneWidget);
      expect(find.text('No drop-off found nearby'), findsNothing);
      expect(find.text('Open city waste site'), findsNothing);
      expect(find.byType(FlutterMap), findsNothing);
      expect(find.text('Should not show'), findsNothing);
      expect(find.byType(LoadingRow), findsNothing);
      expect(h.repo.calls, isEmpty);
      expect(h.locationReads, 0);
      // Recycling is a real diversion: the normal footer.
      expect(find.text('Mark done'), findsOneWidget);
      expect(find.text('Got it'), findsNothing);
    });

    testWidgets('a rule with an osmFilter still asks for places',
        (tester) async {
      final h = _Harness(drops: [_drop('Spot', 100)]);
      await _pump(tester, h, 'battery_lithium');
      expect(h.repo.calls, hasLength(1));
      expect(h.locationReads, 1);
    });
  });

  group('trash-bound rules (divertsFromTrash: false)', () {
    testWidgets('footer reads Got it, not Mark done', (tester) async {
      final h = _Harness();
      await _pump(tester, h, 'battery_alkaline');
      expect(loadRuleBook().byId('battery_alkaline')!.divertsFromTrash, isFalse);
      expect(find.text('Got it'), findsOneWidget);
      expect(find.text('Mark done'), findsNothing);
    });

    testWidgets('Got it logs nothing and shows no "Marked done" toast', (
      tester,
    ) async {
      final h = _Harness();
      await _pump(tester, h, 'battery_alkaline');
      await tester.tap(find.text('Got it'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(h.diversions.logged, isEmpty);
      expect(find.text('Marked done'), findsNothing);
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
      await tester.pumpWidget(ProviderScope(
        overrides: h.overrides,
        child: MaterialApp(
          navigatorKey: navKey,
          theme: buildTheme(),
          home: const Scaffold(body: Text('Underlay page')),
        ),
      ));
      navKey.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => TossScreen(
          ruleId: 'hangers',
          onDone: () async => done++,
        ),
      ));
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
      await tester.tap(find.text('Mark done'));
      await tester.pumpAndSettle();
      expect(h.diversions.logged.map((e) => (e.tier, e.rule.id)), [
        (Tier.toss, 'battery_lithium'),
      ]);
    });

    testWidgets('cooking oil (guidance allows a drop-off) still counts: places '
        'and Mark done', (tester) async {
      final h = _Harness(drops: [_drop('Oil depot', 300)]);
      await _pump(tester, h, 'cooking_oil');
      expect(find.text('Mark done'), findsOneWidget);
      expect(find.text('Got it'), findsNothing);
      expect(find.text('Oil depot'), findsOneWidget);
    });
  });

  group('Mark done goes to the Scan tab root', () {
    testWidgets('from /scan -> /result -> /toss, Result is gone too', (
      tester,
    ) async {
      final h = _Harness(drops: [_drop('Spot', 300)]);
      final router = buildRouter(initialLocation: '/scan');
      addTearDown(router.dispose);
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: h.overrides,
        child: MaterialApp.router(theme: buildTheme(), routerConfig: router),
      ));
      await tester.pumpAndSettle();
      router.push('/result');
      await tester.pumpAndSettle();
      router.push('/toss?rule=battery_lithium');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mark done'));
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
      await tester.pumpWidget(ProviderScope(
        overrides: h.overrides,
        child: MaterialApp.router(theme: buildTheme(), routerConfig: router),
      ));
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
}
