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
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/features/give/give_screen.dart';
import 'package:second_look/features/impact/impact_screen.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/features/scan/scan_screen.dart';
import 'package:second_look/features/toss/toss_screen.dart';
import 'package:second_look/features/use/use_screen.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/theme/app_theme.dart';
import 'package:second_look/widgets/stamp_badge.dart';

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
}) async {
  tester.view.physicalSize = Size(width * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        diversionSummaryProvider.overrideWith((ref) async => summary),
      ],
      child: MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const ImpactScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

double _width(WidgetTester tester, String key) =>
    tester.getSize(find.byKey(ValueKey(key))).width;

void main() {
  setUpAll(loadAppFonts);

  group('ImpactScreen', () {
    testWidgets('shows per-tier counts, totals and the metric line', (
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
      expect(find.text('23'), findsOneWidget);
      expect(find.text('items diverted'), findsOneWidget);
      for (final t in ['Use', 'Give', 'Toss']) {
        expect(find.text(t), findsOneWidget);
      }
      expect(find.text('6'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('8.4 kg'), findsOneWidget);
      expect(find.text('kept out of the trash'), findsOneWidget);
      expect(find.text('21 kg'), findsOneWidget);
      expect(find.text('CO₂e avoided (estimate)'), findsOneWidget);
      expect(
        find.text('9 of 11 hazardous items scanned went to a drop-off'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('impact-meter')), findsOneWidget);
      // 23 stamps, one per item.
      expect(find.byType(StampBadge), findsNWidgets(23));
    });

    testWidgets('tier bar widths grow with counts and stay visible', (
      tester,
    ) async {
      await _pumpImpact(tester, _summary(use: 1, give: 5, toss: 12));
      final use = _width(tester, 'tier-use');
      final give = _width(tester, 'tier-give');
      final toss = _width(tester, 'tier-toss');
      expect(use, greaterThanOrEqualTo(48));
      expect(give, greaterThan(use));
      expect(toss, greaterThan(give));
    });

    testWidgets('zero tiers are hidden from the bar', (tester) async {
      await _pumpImpact(tester, _summary(toss: 3));
      expect(find.byKey(const ValueKey('tier-toss')), findsOneWidget);
      expect(find.byKey(const ValueKey('tier-use')), findsNothing);
      expect(find.byKey(const ValueKey('tier-give')), findsNothing);
    });

    testWidgets('metric: more sent than scanned drops the "of Y" form', (
      tester,
    ) async {
      await _pumpImpact(tester, _summary(toss: 3, sent: 3, scanned: 2));
      expect(
        find.text('3 hazardous items sent to a drop-off'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('impact-meter')), findsNothing);
      expect(find.textContaining('scanned'), findsNothing);
    });

    testWidgets('metric: none sent shows no metric line', (tester) async {
      await _pumpImpact(tester, _summary(use: 2, toss: 1, sent: 0, scanned: 4));
      expect(find.byKey(const ValueKey('impact-metric')), findsNothing);
      expect(find.byKey(const ValueKey('impact-meter')), findsNothing);
    });

    testWidgets('metric: equal sent and scanned reads "X of X"', (tester) async {
      await _pumpImpact(tester, _summary(toss: 2, sent: 2, scanned: 2));
      expect(
        find.text('2 of 2 hazardous items scanned went to a drop-off'),
        findsOneWidget,
      );
    });

    testWidgets('stamp sheet caps at 60 and notes the rest', (tester) async {
      await _pumpImpact(tester, _summary(toss: 70));
      expect(find.byType(StampBadge), findsNWidgets(kMaxStamps));
      expect(find.text('+10 more'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('impact-total'))).data,
        '70',
      );
    });

    testWidgets('stamps run oldest to newest and the dropped ones are oldest', (
      tester,
    ) async {
      // 10 oldest USE (dropped), then 25 GIVE, then 5 TOSS, then 30 USE.
      final history = [
        for (var i = 0; i < 10; i++) Tier.use,
        for (var i = 0; i < 25; i++) Tier.give,
        for (var i = 0; i < 5; i++) Tier.toss,
        for (var i = 0; i < 30; i++) Tier.use,
      ];
      await _pumpImpact(
        tester,
        _summary(use: 40, give: 25, toss: 5, history: history),
      );
      final shown = [
        for (final b in tester.widgetList<StampBadge>(find.byType(StampBadge)))
          b.tier,
      ];
      expect(shown, history.sublist(10));
      expect(find.text('+10 more'), findsOneWidget);
      // The newest stamp is last in reading order.
      final first = tester.getTopLeft(find.byType(StampBadge).first);
      final last = tester.getTopLeft(find.byType(StampBadge).last);
      expect(last.dy > first.dy || last.dx > first.dx, isTrue);
    });

    testWidgets('tiny kg never reads 0.0', (tester) async {
      await _pumpImpact(tester, _summary(toss: 1, kg: 0.01, co2e: 0.003));
      expect(find.text('0.0 kg'), findsNothing);
      expect(find.text('0.01 kg'), findsOneWidget);
      expect(find.text('<0.01 kg'), findsOneWidget); // co2e tile
    });

    testWidgets('exactly 60 stamps shows no "+N more" note', (tester) async {
      await _pumpImpact(tester, _summary(toss: 60));
      expect(find.byType(StampBadge), findsNWidgets(60));
      expect(find.byKey(const ValueKey('impact-stamps-more')), findsNothing);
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
          GoRoute(
            path: '/impact',
            builder: (_, _) => const ImpactScreen(),
          ),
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
      expect(find.text('Nothing yet'), findsOneWidget);
      expect(
        find.text("Scan something you're about to throw out."),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('impact-total')), findsNothing);
      final button = find.widgetWithText(FilledButton, 'Scan item');
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('scan page'), findsOneWidget);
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

    testWidgets('does not overflow at 320 wide with large text', (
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
        width: 320,
        textScale: 1.5,
      );
      expect(tester.takeException(), isNull);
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

  group('Mark done logs a diversion', () {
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
      await pumpScreen(tester, repo, const TossScreen(ruleId: 'battery_lithium'));
      await tester.tap(find.text('Mark done'));
      await tester.pumpAndSettle();
      expect(repo.logged, hasLength(1));
      expect(repo.logged.single.tier, Tier.toss);
      expect(repo.logged.single.rule.id, 'battery_lithium');
    });

    testWidgets('on Give (food) logs a give diversion once', (tester) async {
      final gate = Completer<void>();
      final repo = _GatedRepo(gate.future);
      await pumpScreen(tester, repo, const GiveScreen(scan: food));
      await tester.tap(find.text('Mark done'));
      await tester.pump();
      // A second tap while the first is in flight must not double-log.
      await tester.tap(find.text('Mark done'), warnIfMissed: false);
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
      await tester.tap(find.text('Mark done'));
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
      await tester.tap(find.text('Mark done'));
      await tester.pumpAndSettle();
      expect(repo.logged, isEmpty);
      expect(find.text('Marked done'), findsOneWidget);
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
      await tester.tap(find.text('Mark done'));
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
      await tester.tap(find.text('Mark done'));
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
      expect(find.text('Nothing yet'), findsOneWidget);

      await container.read(diversionLoggerProvider)(
        Tier.toss,
        _rule('battery_lithium'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nothing yet'), findsNothing);
      expect(find.byKey(const ValueKey('impact-total')), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      expect(
        find.text('1 hazardous item sent to a drop-off'),
        findsOneWidget,
      );

      await container.read(diversionLoggerProvider)(
        Tier.use,
        _rule('food_scraps'),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('impact-total'))).data,
          '2');
    });

    testWidgets('Mark done from /toss updates the Impact tab in the app', (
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
          overrides: [
            ..._base(repo),
            routerProvider.overrideWithValue(router),
          ],
          child: const SecondLookApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nothing yet'), findsOneWidget);

      router.push('/toss?rule=battery_lithium');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark done'));
      await tester.pumpAndSettle();

      // Mark done lands on the Scan tab root, not back on a Result screen.
      expect(find.byType(TossScreen), findsNothing);
      expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
      await tester.tap(find.text('Impact'));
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
