import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:second_look/app.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/features/toss/toss_screen.dart';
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
  }) : repo = FakeDropOffRepo(drops, error: repoError, gate: gate);

  final FakeDropOffRepo repo;
  final UserLocation location;
  final List<Uri> launched = [];

  Widget app(String ruleId, {Future<void> Function()? onDone}) {
    return ProviderScope(
      overrides: [
        ruleBookProvider.overrideWith((ref) => loadRuleBook()),
        dropOffRepoProvider.overrideWith((ref) => repo),
        locationProvider.overrideWith((ref) => location),
        tileProviderFactoryProvider.overrideWithValue(BlankTileProvider.new),
        urlLauncherProvider.overrideWithValue((uri) async {
          launched.add(uri);
        }),
      ],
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
}
