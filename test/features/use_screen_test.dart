import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/app.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/data/scan_api.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/features/scan/camera_gateway.dart';
import 'package:second_look/features/scan/scan_screen.dart';
import 'package:second_look/features/use/use_screen.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/theme/app_theme.dart';
import 'package:second_look/widgets/widgets.dart';

import '../support/fakes.dart';
import '../support/load_fonts.dart';

const _plainTip = 'Cook it, freeze it, or blend it into something.';
const _noReuse = 'Nothing to try here. Give it away or toss it.';

const _recipes = [
  Recipe(
    title: 'Banana bread',
    steps: ['Mash 3 ripe bananas.', 'Mix in flour and egg.', 'Bake for 50 minutes.'],
  ),
  Recipe(title: 'French toast', steps: ['Dip bread in egg.', 'Fry until golden.']),
  Recipe(title: 'Frozen banana oats', steps: ['Slice and freeze.', 'Blend with oats.']),
];

ScanResult _food({int? days = 2, String name = 'Bananas'}) => ScanResult(
  itemName: name,
  kind: ItemKind.food,
  categoryId: 'food_scraps',
  confidence: 0.9,
  condition: Condition.good,
  daysLeft: days,
  reusable: false,
);

ScanResult _object(String categoryId, {String name = 'Desk lamp'}) => ScanResult(
  itemName: name,
  kind: ItemKind.object,
  categoryId: categoryId,
  confidence: 0.9,
  condition: Condition.good,
  daysLeft: null,
  reusable: true,
);

List<Override> _overrides(FakeRecipesApi api, [DiversionRepo? repo]) => [
  diversionRepoProvider.overrideWithValue(repo ?? InMemoryDiversionRepo()),
  ruleBookProvider.overrideWith((ref) => loadRuleBook()),
  scanApiProvider.overrideWith((ref) async => api),
];

Future<void> _pump(
  WidgetTester tester,
  ScanResult scan, {
  FakeRecipesApi? api,
  Future<void> Function()? onDone,
  double width = 390,
  double height = 844,
  bool settle = true,
  bool reduceMotion = false,
  double textScale = 1,
}) async {
  tester.view.physicalSize = Size(width * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: _overrides(api ?? FakeRecipesApi(result: _recipes)),
      child: MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduceMotion,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: UseScreen(scan: scan, onDone: onDone),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(loadAppFonts);

  group('food', () {
    testWidgets('food shows days left and recipes', (tester) async {
      final api = FakeRecipesApi(result: _recipes);
      await _pump(tester, _food(days: 2), api: api);

      expect(find.text('Bananas'), findsWidgets);
      expect(find.text('2 days left'), findsOneWidget);
      expect(find.byKey(const ValueKey('days-bar')), findsOneWidget);
      expect(find.text('Banana bread'), findsOneWidget);
      expect(find.text('French toast'), findsOneWidget);
      expect(find.text('Frozen banana oats'), findsOneWidget);
      expect(api.calls.single, (name: 'Bananas', days: 2));
    });

    testWidgets('1 day left is singular', (tester) async {
      await _pump(tester, _food(days: 1));
      expect(find.text('1 day left'), findsOneWidget);
    });

    testWidgets('days_left 0 shows "Use today"', (tester) async {
      await _pump(tester, _food(days: 0));
      expect(find.text('Use today'), findsOneWidget);
      expect(find.textContaining('days left'), findsNothing);
    });

    testWidgets('days_left null shows "Use it up soon" and no bar', (tester) async {
      await _pump(tester, _food(days: null));
      expect(find.text('Use it up soon'), findsOneWidget);
      expect(find.byKey(const ValueKey('days-bar')), findsNothing);
    });

    testWidgets('days bar fills min(days, 5) of 5 segments', (tester) async {
      for (final entry in {0: 0, 2: 2, 5: 5, 9: 5}.entries) {
        await _pump(tester, _food(days: entry.key));
        expect(find.byKey(const ValueKey('days-seg')), findsNWidgets(5));
        expect(find.byKey(const ValueKey('days-seg-on')), findsNWidgets(entry.value),
            reason: 'days ${entry.key}');
      }
    });

    testWidgets('first recipe is expanded, the others collapsed; tap toggles', (
      tester,
    ) async {
      await _pump(tester, _food());
      expect(find.text('Mash 3 ripe bananas.'), findsOneWidget);
      expect(find.text('Dip bread in egg.'), findsNothing);

      await tester.tap(find.text('French toast'));
      await tester.pumpAndSettle();
      expect(find.text('Dip bread in egg.'), findsOneWidget);
      // Others unaffected.
      expect(find.text('Mash 3 ripe bananas.'), findsOneWidget);

      await tester.tap(find.text('Banana bread'));
      await tester.pumpAndSettle();
      expect(find.text('Mash 3 ripe bananas.'), findsNothing);
    });

    testWidgets('recipe tiles are accessible expandable buttons', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _food());
      final first = tester.getSemantics(find.bySemanticsLabel(RegExp('^Banana bread')));
      expect(first.flagsCollection.isExpanded, Tristate.isTrue);
      final second = tester.getSemantics(find.bySemanticsLabel(RegExp('^French toast')));
      expect(second.flagsCollection.isExpanded, Tristate.isFalse);
      expect(tester.getSize(find.byKey(const ValueKey('recipe-header-1'))).height,
          greaterThanOrEqualTo(48));
      handle.dispose();
    });

    testWidgets('recipes failure shows a plain tip instead of an error', (
      tester,
    ) async {
      final api = FakeRecipesApi(error: StateError('boom'));
      await _pump(tester, _food(), api: api);
      expect(find.textContaining(_plainTip), findsOneWidget);
      expect(find.textContaining(RegExp('error|fail|wrong', caseSensitive: false)),
          findsNothing);
      expect(find.text('I used it'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('empty recipe list shows the same plain tip', (tester) async {
      await _pump(tester, _food(), api: FakeRecipesApi());
      expect(find.textContaining(_plainTip), findsOneWidget);
      expect(find.text('Banana bread'), findsNothing);
    });

    testWidgets('scan api itself failing to build shows the plain tip', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ruleBookProvider.overrideWith((ref) => loadRuleBook()),
            scanApiProvider.overrideWith((ref) async => throw StateError('x')),
          ],
          child: MaterialApp(
            theme: buildTheme(),
            home: UseScreen(scan: _food()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(_plainTip), findsOneWidget);
    });

    testWidgets('loading state shows skeleton cards, then the recipes', (
      tester,
    ) async {
      final gate = Completer<void>();
      final api = FakeRecipesApi(result: _recipes, gate: gate);
      await _pump(tester, _food(), api: api, settle: false);
      expect(find.byKey(const ValueKey('recipe-skeletons')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Finding recipes'), findsOneWidget);
      expect(find.text('Banana bread'), findsNothing);
      expect(find.textContaining(_plainTip), findsNothing);
      // Days left do not wait for recipes.
      expect(find.text('2 days left'), findsOneWidget);
      expect(find.text('I used it'), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recipe-skeletons')), findsNothing);
      expect(find.text('Banana bread'), findsOneWidget);
    });

    testWidgets('skeletons hold still under reduced motion', (tester) async {
      final gate = Completer<void>();
      final api = FakeRecipesApi(result: _recipes, gate: gate);
      await _pump(tester, _food(), api: api, settle: false, reduceMotion: true);
      expect(find.byKey(const ValueKey('recipe-skeletons')), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('answer card shows the rule emoji medallion', (tester) async {
      await _pump(tester, _food());
      final emoji = loadRuleBook().byId('food_scraps')!.emoji;
      expect(emoji, isNotEmpty);
      expect(find.text(emoji), findsOneWidget);
      expect(find.byType(Medallion), findsOneWidget);
    });

    testWidgets('a rebuild does not call the recipes api again', (tester) async {
      final api = FakeRecipesApi(result: _recipes);
      await _pump(tester, _food(), api: api);
      await tester.tap(find.text('French toast'));
      await tester.pumpAndSettle();
      expect(api.calls, hasLength(1));
    });
  });

  group('object', () {
    testWidgets('object shows the rule reuse tip', (tester) async {
      final api = FakeRecipesApi(result: _recipes);
      await _pump(tester, _object('small_appliance'), api: api);
      final tip = loadRuleBook().byId('small_appliance')!.reuseTip!;
      expect(find.text(tip), findsOneWidget);
      expect(find.byKey(const ValueKey('days-bar')), findsNothing);
      expect(find.text('Banana bread'), findsNothing);
      expect(api.calls, isEmpty);
    });

    testWidgets('no reuseTip shows the fallback', (tester) async {
      await _pump(tester, _object('cooking_oil', name: 'Cooking oil'));
      expect(find.text(_noReuse), findsOneWidget);
      expect(find.text('I used it'), findsOneWidget);
    });

    testWidgets('unknown rule id shows the fallback', (tester) async {
      await _pump(tester, _object('nope'));
      expect(find.text(_noReuse), findsOneWidget);
    });

    testWidgets('hazardous never gets a reuse suggestion', (tester) async {
      await _pump(
        tester,
        const ScanResult(
          itemName: 'Propane',
          kind: ItemKind.hazardous,
          categoryId: 'propane_cylinder',
          confidence: 0.9,
          condition: Condition.na,
          daysLeft: null,
          reusable: false,
        ),
      );
      expect(
        find.text(loadRuleBook().byId('propane_cylinder')!.reuseTip!),
        findsNothing,
      );
      expect(find.text("Use isn't offered for this item."), findsOneWidget);
    });
  });

  group('I used it', () {
    testWidgets('calls onDone once and toasts', (tester) async {
      var done = 0;
      await _pump(tester, _food(), onDone: () async => done++);
      await tester.tap(find.text('I used it'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(done, 1);
      expect(find.text('Logged: I used it'), findsOneWidget);
    });

    testWidgets('without onDone it still toasts and does not crash', (tester) async {
      await _pump(tester, _food());
      await tester.tap(find.text('I used it'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Logged: I used it'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('onDone throwing: error toast, stays, button re-enabled', (
      tester,
    ) async {
      var calls = 0;
      await _pump(tester, _food(), onDone: () async {
        calls++;
        throw StateError('db down');
      });
      await tester.tap(find.text('I used it'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't save that. Try again."), findsOneWidget);
      expect(find.text('Logged: I used it'), findsNothing);
      expect(find.byType(UseScreen), findsOneWidget);
      await tester.tap(find.text('I used it'));
      await tester.pumpAndSettle();
      expect(calls, 2);
    });

    testWidgets('double tap calls onDone once', (tester) async {
      final gate = Completer<void>();
      var calls = 0;
      await _pump(tester, _food(), onDone: () {
        calls++;
        return gate.future;
      });
      await tester.tap(find.text('I used it'));
      await tester.pump();
      await tester.tap(find.text('I used it'), warnIfMissed: false);
      await tester.pump();
      expect(calls, 1);
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('success fires a success haptic, failure does not', (
      tester,
    ) async {
      final haptics = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'HapticFeedback.vibrate') {
              haptics.add(call.arguments as String);
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      var fail = true;
      await _pump(tester, _food(), onDone: () async {
        if (fail) throw StateError('db down');
      });
      await tester.tap(find.text('I used it'));
      await tester.pumpAndSettle();
      expect(haptics, ['HapticFeedbackType.selectionClick']);

      haptics.clear();
      fail = false;
      await tester.tap(find.text('I used it'));
      await tester.pumpAndSettle();
      expect(haptics, [
        'HapticFeedbackType.selectionClick',
        'HapticFeedbackType.mediumImpact',
      ]);
    });

    testWidgets('success pops back to the previous page', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: _overrides(FakeRecipesApi(result: _recipes)),
          child: MaterialApp(
            theme: buildTheme(),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => UseScreen(scan: _food(), onDone: () async {}),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('I used it'));
      await tester.pumpAndSettle();
      expect(find.byType(UseScreen), findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('Back while onDone runs does not pop the page underneath', (
      tester,
    ) async {
      final gate = Completer<void>();
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: _overrides(FakeRecipesApi(result: _recipes)),
          child: MaterialApp(
            theme: buildTheme(),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          UseScreen(scan: _food(), onDone: () => gate.future),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('I used it'));
      await tester.pump();
      await tester.tap(find.byType(PebbleBackButton));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('layout', () {
    testWidgets('long text does not overflow at 320 wide', (tester) async {
      final long = List.filled(12, 'wordy').join(' ');
      final api = FakeRecipesApi(
        result: [
          Recipe(title: 'A very long recipe title that keeps on going $long', steps: [
            'A very long step $long $long',
            'Another very long step $long',
          ]),
          Recipe(title: 'Second $long', steps: ['one', 'two']),
        ],
      );
      await _pump(
        tester,
        _food(name: 'A banana with a very long item name that wraps $long'),
        api: api,
        width: 320,
        height: 640,
      );
      expect(tester.takeException(), isNull);
      await _pump(
        tester,
        _object('small_appliance', name: 'Long $long'),
        width: 320,
        height: 640,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('large text on a small screen does not overflow', (tester) async {
      await _pump(tester, _food(days: 3), width: 320, height: 568, textScale: 1.3);
      expect(tester.takeException(), isNull);
      await _pump(
        tester,
        _object('small_appliance'),
        width: 320,
        height: 568,
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('reduced motion expands tiles without animating', (tester) async {
      await _pump(tester, _food(), reduceMotion: true);
      await tester.tap(find.text('French toast'));
      await tester.pump();
      expect(find.text('Dip bread in egg.'), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  testWidgets('router /use route builds UseScreen from the scan extra', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._overrides(FakeRecipesApi(result: _recipes)),
          routerProvider.overrideWith((ref) {
            final r = buildRouter(initialLocation: '/use', initialExtra: _food());
            ref.onDispose(r.dispose);
            return r;
          }),
        ],
        child: const SecondLookApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(UseScreen), findsOneWidget);
    expect(find.text('Banana bread'), findsOneWidget);
  });

  group('mark done navigation', () {
    testWidgets('goes to the Scan tab root, not back to Result', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final repo = InMemoryDiversionRepo();
      final router = buildRouter(initialLocation: '/scan');
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ..._overrides(FakeRecipesApi(result: _recipes), repo),
            cameraGatewayProvider.overrideWithValue(FakeCameraGateway()),
            scanCacheProvider.overrideWithValue(InMemoryScanCache()),
          ],
          child: MaterialApp.router(theme: buildTheme(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      router.push('/result');
      await tester.pumpAndSettle();
      router.push('/use', extra: _food());
      await tester.pumpAndSettle();

      await tester.tap(find.text('I used it'));
      await tester.pumpAndSettle();

      expect(find.byType(UseScreen), findsNothing);
      expect(find.byKey(ScanScreen.shutterKey), findsOneWidget);
      expect(router.canPop(), isFalse);
      expect(repo.logged.single.tier, Tier.use);
    });
  });
}
