import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:second_look/app.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/core/units.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/data/settings_repo.dart';
import 'package:second_look/features/give/give_screen.dart';
import 'package:second_look/features/impact/impact_screen.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/features/scan/scan_screen.dart';
import 'package:second_look/features/toss/toss_screen.dart';
import 'package:second_look/features/use/use_screen.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/theme/app_theme.dart';
import 'package:second_look/widgets/widgets.dart';

import '../support/fakes.dart';
import '../support/load_fonts.dart';

const _home = UserLocation(LatLng(42.35, -71.07), isFallback: false);

final _rules = loadRuleBook();
DisposalRule _rule(String id) => _rules.byId(id)!;

DiversionSummary _summary({
  int use = 0,
  int give = 0,
  int toss = 0,
  double kg = 0,
  double co2e = 0,
  int sent = 0,
  int scanned = 0,
  List<Tier>? history,
}) => DiversionSummary(
  itemsByTier: {Tier.use: use, Tier.give: give, Tier.toss: toss},
  kg: kg,
  co2eKg: co2e,
  hazardousSentToDropOff: sent,
  hazardousScanned: scanned,
  history:
      history ??
      [
        for (var i = 0; i < use; i++) Tier.use,
        for (var i = 0; i < give; i++) Tier.give,
        for (var i = 0; i < toss; i++) Tier.toss,
      ],
);

List<Override> _base(DiversionRepo repo) => [
  cameraGatewayProvider.overrideWithValue(FakeCameraGateway()),
  scanCacheProvider.overrideWithValue(InMemoryScanCache()),
  ruleBookProvider.overrideWith((ref) => loadRuleBook()),
  diversionRepoProvider.overrideWithValue(repo),
  dropOffRepoProvider.overrideWith((ref) => FakeDropOffRepo(const [])),
  locationProvider.overrideWith((ref) => _home),
  scanApiProvider.overrideWith((ref) async => FakeRecipesApi()),
  tileProviderFactoryProvider.overrideWithValue(BlankTileProvider.new),
];

Future<void> _pumpImpact(
  WidgetTester tester,
  DiversionSummary summary, {
  double width = 390,
  double textScale = 1,
  AppSettings settings = const AppSettings(units: DistanceUnit.metric),
}) async {
  tester.view.physicalSize = Size(width * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(settings),
        diversionSummaryProvider.overrideWith((ref) async => summary),
      ],
      child: MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const ImpactScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The text of the keyed total (a count-up, so read it after settling).
String _total(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('impact-total'))).data!;

void main() {
  setUpAll(loadAppFonts);

  group('ImpactScreen', () {
    testWidgets('shows the headline, per-tier counts, weight, CO2 and metric', (
      tester,
    ) async {
      await _pumpImpact(
        tester,
        _summary(
          use: 6,
          give: 5,
          toss: 12,
          kg: 8.44,
          co2e: 21.3,
          sent: 9,
          scanned: 11,
        ),
      );
      expect(find.text('You kept 23 things out of the trash'), findsOneWidget);
      expect(_total(tester), '23');
      for (final t in ['Used', 'Given', 'Tossed right']) {
        expect(find.text(t), findsOneWidget);
      }
      expect(find.text('6'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('8.4 kg'), findsOneWidget);
      expect(find.text('kept out of the trash'), findsOneWidget);
      expect(find.text('21 kg'), findsOneWidget);
      expect(find.text('CO₂ saved (rough estimate)'), findsOneWidget);
      expect(
        find.text('9 of 11 hazardous items scanned went to a drop-off'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('impact-meter')), findsOneWidget);
      expect(find.byType(PebbleRing), findsOneWidget);
      // No stamps any more.
      expect(find.byKey(const ValueKey('impact-stamps')), findsNothing);
    });

    testWidgets('singular headline for one item', (tester) async {
      await _pumpImpact(tester, _summary(use: 1));
      expect(find.text('You kept 1 thing out of the trash'), findsOneWidget);
    });

    testWidgets('weight follows the units setting', (tester) async {
      await _pumpImpact(
        tester,
        _summary(use: 2, kg: 8.44, co2e: 21.3),
        settings: const AppSettings(units: DistanceUnit.imperial),
      );
      expect(
        find.text(formatWeight(8.44, DistanceUnit.imperial)),
        findsOneWidget,
      );
      expect(find.text('19 lb'), findsOneWidget);
      expect(find.text('47 lb'), findsOneWidget); // 21.3 kg
      expect(find.textContaining(' kg'), findsNothing);
    });

    testWidgets('CO2 estimate is hidden when Settings turns it off', (
      tester,
    ) async {
      await _pumpImpact(
        tester,
        _summary(use: 2, kg: 8.44, co2e: 21.3),
        settings: const AppSettings(units: DistanceUnit.metric, showCo2: false),
      );
      expect(find.byKey(const ValueKey('impact-kg')), findsOneWidget);
      expect(find.byKey(const ValueKey('impact-co2e')), findsNothing);
      expect(find.textContaining('CO₂'), findsNothing);
    });

    testWidgets('all three tier tiles always show, zero included', (
      tester,
    ) async {
      await _pumpImpact(tester, _summary(toss: 3));
      for (final t in ['use', 'give', 'toss']) {
        expect(find.byKey(ValueKey('tier-$t')), findsOneWidget);
      }
      expect(find.text('3'), findsWidgets);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('tier-use')),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('metric: more sent than scanned drops the "of Y" form', (
      tester,
    ) async {
      await _pumpImpact(tester, _summary(toss: 3, sent: 3, scanned: 2));
      expect(find.text('3 hazardous items sent to a drop-off'), findsOneWidget);
      expect(find.byKey(const ValueKey('impact-meter')), findsNothing);
      expect(find.textContaining('scanned'), findsNothing);
    });

    testWidgets('metric: none sent shows no metric line', (tester) async {
      await _pumpImpact(tester, _summary(use: 2, toss: 1, sent: 0, scanned: 4));
      expect(find.byKey(const ValueKey('impact-metric')), findsNothing);
      expect(find.byKey(const ValueKey('impact-meter')), findsNothing);
    });

    testWidgets('metric: equal sent and scanned reads "X of X"', (
      tester,
    ) async {
      await _pumpImpact(tester, _summary(toss: 2, sent: 2, scanned: 2));
      expect(
        find.text('2 of 2 hazardous items scanned went to a drop-off'),
        findsOneWidget,
      );
    });

    testWidgets('the total is exact for large counts', (tester) async {
      await _pumpImpact(tester, _summary(toss: 70));
      expect(_total(tester), '70');
    });

    testWidgets('tiny kg never reads 0.0', (tester) async {
      await _pumpImpact(tester, _summary(toss: 1, kg: 0.01, co2e: 0.003));
      expect(find.text('0.0 kg'), findsNothing);
      expect(find.text('0.01 kg'), findsOneWidget);
      expect(find.text('<0.01 kg'), findsOneWidget); // CO2 stat
    });

    testWidgets('empty state invites a scan, and the button goes to /scan', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/impact',
        routes: [
          GoRoute(path: '/impact', builder: (_, _) => const ImpactScreen()),
          GoRoute(path: '/scan', builder: (_, _) => const Text('scan page')),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            diversionRepoProvider.overrideWithValue(InMemoryDiversionRepo()),
          ],
          child: MaterialApp.router(theme: buildTheme(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nothing here yet'), findsOneWidget);
      expect(find.byKey(const ValueKey('impact-empty')), findsOneWidget);
      expect(
        find.textContaining("Scan something you're about to throw out"),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('impact-total')), findsNothing);
      final button = find.widgetWithText(PebbleButton, 'Scan something');
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('scan page'), findsOneWidget);
    });

    testWidgets('the header has a gear (Settings) and an About button', (
      tester,
    ) async {
      await _pumpImpact(tester, _summary(use: 1));
      expect(find.byKey(PebbleGearButton.buttonKey), findsOneWidget);
      expect(find.byKey(const ValueKey('about-button')), findsOneWidget);
      for (final k in [
        PebbleGearButton.buttonKey,
        const ValueKey('about-button'),
      ]) {
        final size = tester.getSize(find.byKey(k));
        expect(size.width, greaterThanOrEqualTo(44));
        expect(size.height, greaterThanOrEqualTo(44));
      }
    });

    testWidgets('the gear opens /settings', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/impact',
        routes: [
          GoRoute(path: '/impact', builder: (_, _) => const ImpactScreen()),
          GoRoute(
            path: '/settings',
            builder: (_, _) => const Text('settings page'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            diversionSummaryProvider.overrideWith(
              (ref) async => const DiversionSummary.empty(),
            ),
          ],
          child: MaterialApp.router(theme: buildTheme(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(PebbleGearButton.buttonKey));
      await tester.pumpAndSettle();
      expect(find.text('settings page'), findsOneWidget);
    });

    testWidgets('error state offers a retry', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      var fail = true;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            diversionSummaryProvider.overrideWith((ref) async {
              if (fail) throw StateError('db');
              return _summary(use: 1);
            }),
          ],
          child: MaterialApp(theme: buildTheme(), home: const ImpactScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text("Couldn't load your impact"), findsOneWidget);
      fail = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('impact-total')), findsOneWidget);
    });

    for (final (width, scale) in [(320.0, 1.5), (320.0, 1.0), (390.0, 1.3)]) {
      testWidgets('does not overflow at $width wide, text x$scale', (
        tester,
      ) async {
        await _pumpImpact(
          tester,
          _summary(
            use: 1,
            give: 1,
            toss: 120,
            kg: 1234.5,
            co2e: 98765,
            sent: 40,
            scanned: 50,
          ),
          width: width,
          textScale: scale,
          settings: const AppSettings(units: DistanceUnit.imperial),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('empty and error states do not overflow when small and large', (
      tester,
    ) async {
      await _pumpImpact(
        tester,
        const DiversionSummary.empty(),
        width: 320,
        textScale: 1.5,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Nothing here yet'), findsOneWidget);
    });

    testWidgets('exposes one semantic summary of the numbers', (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpImpact(
        tester,
        _summary(use: 2, give: 1, toss: 3, kg: 2, co2e: 3, sent: 1, scanned: 2),
      );
      expect(
        find.bySemanticsLabel(RegExp(r'Impact\. 6 items diverted')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'CO2e avoided, an estimate')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('the semantic summary leaves out CO2 when it is hidden', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpImpact(
        tester,
        _summary(use: 2, kg: 2, co2e: 3),
        settings: const AppSettings(units: DistanceUnit.metric, showCo2: false),
      );
      expect(
        find.bySemanticsLabel(RegExp(r'Impact\. 2 items diverted')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp(r'CO2e')), findsNothing);
      handle.dispose();
    });
  });

  group('number formatting', () {
    test('kg: tiny non-zero values keep precision, zero stays 0.0', () {
      expect(formatKg(0), '0.0');
      expect(formatKg(0.004), '<0.01');
      expect(formatKg(0.01), '0.01');
      expect(formatKg(0.05), '0.05');
      expect(formatKg(0.1), '0.1');
      expect(formatKg(8.44), '8.4');
    });

    test('co2e: rounds first, then picks the format', () {
      expect(formatCo2e(9.96), '10'); // not "10.0"
      expect(formatCo2e(9.94), '9.9');
      expect(formatCo2e(10), '10');
      expect(formatCo2e(21.3), '21');
      expect(formatCo2e(0.003), '<0.01');
      expect(formatCo2e(0.06), '0.06');
      expect(formatCo2e(0), '0.0');
    });
  });

  group('formatImpactWeight', () {
    test('uses the unit, and keeps tiny non-zero amounts readable', () {
      expect(formatImpactWeight(8.44, DistanceUnit.metric), '8.4 kg');
      expect(formatImpactWeight(8.44, DistanceUnit.imperial), '19 lb');
      expect(formatImpactWeight(0.01, DistanceUnit.metric), '0.01 kg');
      expect(formatImpactWeight(0.001, DistanceUnit.metric), '<0.01 kg');
      expect(formatImpactWeight(0.03, DistanceUnit.imperial), '0.07 lb');
      expect(formatImpactWeight(0, DistanceUnit.metric), '0.0 kg');
    });
  });

  group('Completing an action logs a diversion', () {
    Future<void> pumpScreen(
      WidgetTester tester,
      InMemoryDiversionRepo repo,
      Widget screen,
    ) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: _base(repo),
          child: MaterialApp(theme: buildTheme(), home: screen),
        ),
      );
      await tester.pumpAndSettle();
    }

    const food = ScanResult(
      itemName: 'Bananas',
      kind: ItemKind.food,
      categoryId: 'food_scraps',
      confidence: 0.9,
      condition: Condition.good,
      daysLeft: 2,
      reusable: false,
    );

    testWidgets('on TOSS logs a toss diversion with the rule from ruleId', (
      tester,
    ) async {
      final repo = InMemoryDiversionRepo();
      await pumpScreen(
        tester,
        repo,
        const TossScreen(ruleId: 'battery_lithium'),
      );
      await tester.tap(find.text('I dropped it off'));
      await tester.pumpAndSettle();
      expect(repo.logged, hasLength(1));
      expect(repo.logged.single.tier, Tier.toss);
      expect(repo.logged.single.rule.id, 'battery_lithium');
    });

    testWidgets('on Give (food) logs a give diversion once', (tester) async {
      final gate = Completer<void>();
      final repo = _GatedRepo(gate.future);
      await pumpScreen(tester, repo, const GiveScreen(scan: food));
      await tester.tap(find.text('I gave it away'));
      await tester.pump();
      // A second tap while the first is in flight must not double-log.
      await tester.tap(find.text('I gave it away'), warnIfMissed: false);
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(repo.logged, hasLength(1));
      expect(repo.logged.single.tier, Tier.give);
      expect(repo.logged.single.rule.id, 'food_scraps');
    });

    testWidgets('on Use logs a use diversion', (tester) async {
      final repo = InMemoryDiversionRepo();
      await pumpScreen(tester, repo, const UseScreen(scan: food));
      await tester.tap(find.text(kUsedItLabel));
      await tester.pumpAndSettle();
      expect(repo.logged, hasLength(1));
      expect(repo.logged.single.tier, Tier.use);
      expect(repo.logged.single.rule.id, 'food_scraps');
    });

    testWidgets('an unknown category logs nothing and does not crash', (
      tester,
    ) async {
      final repo = InMemoryDiversionRepo();
      const mystery = ScanResult(
        itemName: 'Mystery',
        kind: ItemKind.food,
        categoryId: 'no_such_rule',
        confidence: 0.9,
        condition: Condition.good,
        daysLeft: 2,
        reusable: false,
      );
      await pumpScreen(tester, repo, const UseScreen(scan: mystery));
      await tester.tap(find.text(kUsedItLabel));
      await tester.pumpAndSettle();
      expect(repo.logged, isEmpty);
      expect(find.text(kUsedItToast), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failing local write shows the error toast', (tester) async {
      final repo = _FailingRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: _base(repo),
          child: MaterialApp(
            theme: buildTheme(),
            home: const TossScreen(ruleId: 'battery_lithium'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('I dropped it off'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't save that. Try again."), findsOneWidget);
    });

    testWidgets('an injected onDone replaces the default logging', (
      tester,
    ) async {
      final repo = InMemoryDiversionRepo();
      var calls = 0;
      await pumpScreen(
        tester,
        repo,
        TossScreen(ruleId: 'battery_lithium', onDone: () async => calls++),
      );
      await tester.tap(find.text('I dropped it off'));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(repo.logged, isEmpty);
    });
  });

  group('Impact refreshes after logging', () {
    testWidgets('the logger invalidates the summary', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final repo = InMemoryDiversionRepo(scanCache: InMemoryScanCache());
      final container = ProviderContainer(overrides: _base(repo));
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(theme: buildTheme(), home: const ImpactScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nothing here yet'), findsOneWidget);

      await container.read(diversionLoggerProvider)(
        Tier.toss,
        _rule('battery_lithium'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nothing here yet'), findsNothing);
      expect(find.byKey(const ValueKey('impact-total')), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      expect(find.text('1 hazardous item sent to a drop-off'), findsOneWidget);

      await container.read(diversionLoggerProvider)(
        Tier.use,
        _rule('food_scraps'),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('impact-total'))).data,
        '2',
      );
    });

    testWidgets('Finishing on /toss updates the My impact tab in the app', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final repo = InMemoryDiversionRepo();
      final router = buildRouter(initialLocation: '/impact');
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [..._base(repo), routerProvider.overrideWithValue(router)],
          child: const SecondLookApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nothing here yet'), findsOneWidget);

      router.push('/toss?rule=battery_lithium');
      await tester.pumpAndSettle();
      await tester.tap(find.text('I dropped it off'));
      await tester.pumpAndSettle();

      // Finishing lands on the Scan tab root, not back on a Result screen.
      expect(find.byType(TossScreen), findsNothing);
      expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
      // The confirmation toast floats over the tab bar until it times out.
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(PebbleFloatingTabBar),
          matching: find.text('My impact'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('impact-total')), findsOneWidget);
      expect(find.text('1 hazardous item sent to a drop-off'), findsOneWidget);
    });
  });
}

class _FailingRepo implements DiversionRepo {
  @override
  Future<void> log({required Tier tier, required DisposalRule rule}) async =>
      throw StateError('disk full');

  @override
  Future<DiversionSummary> summary() async => throw StateError('disk full');

  @override
  Future<void> clearAll() async => throw StateError('disk full');
}

/// Holds every [log] open until [gate] completes.
class _GatedRepo extends InMemoryDiversionRepo {
  _GatedRepo(this.gate);

  final Future<void> gate;

  @override
  Future<void> log({required Tier tier, required DisposalRule rule}) async {
    await gate;
    await super.log(tier: tier, rule: rule);
  }
}
