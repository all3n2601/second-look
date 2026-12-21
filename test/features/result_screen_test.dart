import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/app.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/data/scan_api.dart';
import 'package:second_look/data/settings_repo.dart';
import 'package:second_look/features/give/give_screen.dart';
import 'package:second_look/features/result/category_picker.dart';
import 'package:second_look/features/result/result_args.dart';
import 'package:second_look/features/toss/toss_screen.dart';
import 'package:second_look/features/use/use_screen.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/theme/tokens.dart';
import 'package:second_look/widgets/widgets.dart';

import '../support/fakes.dart';
import '../support/load_fonts.dart';

Widget _result(
  ResultArgs args, {
  RuleBook? rules,
  AppSettings settings = const AppSettings(),
}) {
  final book = rules ?? loadRuleBook();
  return ProviderScope(
    overrides: [
      initialSettingsProvider.overrideWithValue(settings),
      ruleBookProvider.overrideWith((ref) => book),
      // The Toss screen is reachable from here; keep it off the network.
      dropOffRepoProvider.overrideWith((ref) => FakeDropOffRepo(const [])),
      // Same for the Use screen's recipes.
      scanApiProvider.overrideWith((ref) async => FakeRecipesApi()),
      locationProvider.overrideWith(
        (ref) => const UserLocation(kFallbackLocation, isFallback: true),
      ),
      routerProvider.overrideWith((ref) {
        final r = buildRouter(initialLocation: '/result', initialExtra: args);
        ref.onDispose(r.dispose);
        return r;
      }),
    ],
    child: const SecondLookApp(),
  );
}

String _longRules(String id) {
  final long = List.filled(12, 'Sentence without a stop').join(' ');
  return '''
{"method":"test","rules":[{"id":"$id","name":"Thing","kind":"object",
"emoji":"X","headline":"Short answer.",
"hazard":"low","guidance":"$long","reuseTip":"$long","kgPerItem":1.0,
"co2ePerItem":1.0,"source":"https://example.com"}]}''';
}

final _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

/// Records HapticFeedback calls (the platform channel the services layer uses).
List<String> _recordHaptics(WidgetTester tester) {
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        calls.add(call.arguments as String);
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
  return calls;
}

Color _cardColor(WidgetTester tester, Finder block) => tester
    .widget<PebbleCard>(
      find.descendant(of: block, matching: find.byType(PebbleCard)),
    )
    .color;

ScanResult _scanOf(
  String categoryId,
  ItemKind kind, {
  double confidence = 0.9,
  Condition condition = Condition.poor,
}) => ScanResult(
  itemName: 'Thing',
  kind: kind,
  categoryId: categoryId,
  confidence: confidence,
  condition: condition,
  daysLeft: null,
  reusable: false,
);

void main() {
  setUpAll(loadAppFonts);

  final book = loadRuleBook();

  testWidgets('fresh food: medallion, name, chip, green answer card with its '
      'headline, days bar and one button, then Give and Toss quiet cards in '
      'order', (tester) async {
    await tester.pumpWidget(_result(const ResultArgs(scan: bananaScan)));
    await tester.pumpAndSettle();
    final rule = book.byId('food_scraps')!;

    expect(find.text('Bananas'), findsOneWidget);
    expect(find.text("We're pretty sure"), findsOneWidget);
    expect(find.textContaining('% sure'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('result-medallion')),
        matching: find.text(rule.emoji),
      ),
      findsOneWidget,
    );

    final block = find.byKey(const ValueKey('result-block'));
    expect(block, findsOneWidget);
    expect(_cardColor(tester, block), Tokens.use);
    expect(
      find.descendant(of: block, matching: find.text(rule.headline)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: block, matching: find.text('Use it')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: block, matching: find.text('2 days left')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: block,
        matching: find.byKey(const ValueKey('days-seg-on')),
      ),
      findsNWidgets(2),
    );
    // One button on the card.
    expect(
      find.descendant(of: block, matching: find.byType(PebbleButton)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: block, matching: find.text('See how')),
      findsOneWidget,
    );

    final giveY = tester
        .getTopLeft(find.byKey(const ValueKey('result-row-1')))
        .dy;
    final tossY = tester
        .getTopLeft(find.byKey(const ValueKey('result-row-2')))
        .dy;
    expect(giveY, lessThan(tossY));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('result-row-1')),
        matching: find.text('Give it'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('result-row-2')),
        matching: find.text('Toss it right'),
      ),
      findsOneWidget,
    );
    expect(find.text("Don't put it in the bin"), findsNothing);
    expect(
      find.text("Use and Give aren't offered for hazardous items."),
      findsNothing,
    );
    expect(find.byType(PebbleGearButton), findsOneWidget);
    expect(find.byType(PebbleBackButton), findsOneWidget);
  });

  testWidgets('confidence chip: pretty sure from 0.85, best guess below', (
    tester,
  ) async {
    Future<void> show(double c) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _result(
          ResultArgs(scan: _scanOf('textile', ItemKind.object, confidence: c)),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(0.85);
    expect(find.text("We're pretty sure"), findsOneWidget);
    expect(find.text('Best guess'), findsNothing);
    await show(0.84);
    expect(find.text('Best guess'), findsOneWidget);
    expect(find.text("We're pretty sure"), findsNothing);
    await show(0.6);
    expect(find.text('Best guess'), findsOneWidget);
  });

  group('answer button label', () {
    testWidgets(
      'says "See drop-offs" when the category has a drop-off search',
      (tester) async {
        await tester.pumpWidget(
          _result(
            ResultArgs(scan: _scanOf('battery_lithium', ItemKind.hazardous)),
          ),
        );
        await tester.pumpAndSettle();
        final block = find.byKey(const ValueKey('result-block'));
        expect(
          find.descendant(of: block, matching: find.text('See drop-offs')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: block, matching: find.text('See how')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'says "See how" when osmFilter is empty (no drop-off concept)',
      (tester) async {
        expect(book.byId('battery_alkaline')!.osmFilter, isEmpty);
        await tester.pumpWidget(
          _result(
            ResultArgs(scan: _scanOf('battery_alkaline', ItemKind.object)),
          ),
        );
        await tester.pumpAndSettle();
        final block = find.byKey(const ValueKey('result-block'));
        expect(
          find.descendant(of: block, matching: find.text('Toss it right')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: block, matching: find.text('See how')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: block, matching: find.text('See drop-offs')),
          findsNothing,
        );
      },
    );
  });

  testWidgets(
    'fresh food USE card shows the days bar; none without days_left',
    (tester) async {
      await tester.pumpWidget(_result(const ResultArgs(scan: bananaScan)));
      await tester.pumpAndSettle();
      final block = find.byKey(const ValueKey('result-block'));
      expect(
        find.descendant(
          of: block,
          matching: find.byKey(const ValueKey('days-bar')),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('food USE card without days_left shows no days bar', (
    tester,
  ) async {
    const noDays = ScanResult(
      itemName: 'Rice',
      kind: ItemKind.food,
      categoryId: 'food_scraps',
      confidence: 0.9,
      condition: Condition.good,
      daysLeft: null,
      reusable: false,
    );
    await tester.pumpWidget(_result(const ResultArgs(scan: noDays)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('result-block')), findsOneWidget);
    expect(find.byKey(const ValueKey('days-bar')), findsNothing);
  });

  testWidgets('hazardous and object cards never show the days bar', (
    tester,
  ) async {
    await tester.pumpWidget(_result(const ResultArgs(scan: batteryScan)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('days-bar')), findsNothing);
  });

  group('hazardous result', () {
    testWidgets('amber card leads with "Don\'t put it in the bin", then the '
        'headline, one button, and no other tier', (tester) async {
      await tester.pumpWidget(_result(const ResultArgs(scan: batteryScan)));
      await tester.pumpAndSettle();
      final rule = book.byId('battery_lithium')!;
      final block = find.byKey(const ValueKey('result-block'));

      expect(_cardColor(tester, block), Tokens.toss);
      final first = find.descendant(
        of: block,
        matching: find.text("Don't put it in the bin"),
      );
      final headline = find.descendant(
        of: block,
        matching: find.text(rule.headline),
      );
      expect(first, findsOneWidget);
      expect(headline, findsOneWidget);
      expect(
        tester.getTopLeft(first).dy,
        lessThan(tester.getTopLeft(headline).dy),
      );
      expect(find.byKey(const ValueKey('result-row-1')), findsNothing);
      expect(
        find.descendant(of: block, matching: find.byType(PebbleButton)),
        findsOneWidget,
      );
      expect(find.text('Best guess'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('result-medallion')),
          matching: find.text(rule.emoji),
        ),
        findsOneWidget,
      );
    });

    testWidgets('extra reminder lines show by default', (tester) async {
      await tester.pumpWidget(_result(const ResultArgs(scan: batteryScan)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('hazard-nudges')), findsOneWidget);
      expect(find.textContaining('Fire risk.'), findsOneWidget);
      expect(
        find.text("Use and Give aren't offered for hazardous items."),
        findsOneWidget,
      );
    });

    testWidgets('extra reminders go away with showHazardNudges off, but the '
        'core line stays', (tester) async {
      await tester.pumpWidget(
        _result(
          const ResultArgs(scan: batteryScan),
          settings: const AppSettings(showHazardNudges: false),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('hazard-nudges')), findsNothing);
      expect(find.textContaining('Fire risk.'), findsNothing);
      expect(
        find.text("Use and Give aren't offered for hazardous items."),
        findsNothing,
      );
      expect(find.text("Don't put it in the bin"), findsOneWidget);
    });

    testWidgets('the card has no entrance animation (non-hazardous eases '
        'in)', (tester) async {
      Finder eased() => find.ancestor(
        of: find.byKey(const ValueKey('result-block')),
        matching: find.byType(TweenAnimationBuilder<double>),
      );
      await tester.pumpWidget(_result(const ResultArgs(scan: batteryScan)));
      await tester.pumpAndSettle();
      expect(eased(), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_result(const ResultArgs(scan: bananaScan)));
      await tester.pumpAndSettle();
      expect(eased(), findsOneWidget);
    });
  });

  group('haptics', () {
    testWidgets('a hazardous result opens with a warning tap', (tester) async {
      final calls = _recordHaptics(tester);
      await tester.pumpWidget(_result(const ResultArgs(scan: batteryScan)));
      await tester.pumpAndSettle();
      expect(calls, ['HapticFeedbackType.heavyImpact']);
    });

    testWidgets('a non-hazardous result opens silently', (tester) async {
      final calls = _recordHaptics(tester);
      await tester.pumpWidget(_result(const ResultArgs(scan: bananaScan)));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
    });

    testWidgets('no warning tap when haptics are off', (tester) async {
      final calls = _recordHaptics(tester);
      await tester.pumpWidget(
        _result(
          const ResultArgs(scan: batteryScan),
          settings: const AppSettings(haptics: false),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
    });

    testWidgets('tapping the answer button ticks', (tester) async {
      final calls = _recordHaptics(tester);
      await tester.pumpWidget(_result(const ResultArgs(scan: bananaScan)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('result-action')));
      await tester.pumpAndSettle();
      expect(calls, ['HapticFeedbackType.selectionClick']);
    });
  });

  group('medallion', () {
    testWidgets('shows the user\'s own photo when the scan has one', (
      tester,
    ) async {
      await tester.pumpWidget(
        _result(ResultArgs(scan: bananaScan, photo: _pngBytes)),
      );
      await tester.pumpAndSettle();
      final m = tester.widget<Medallion>(
        find.byKey(const ValueKey('result-medallion')),
      );
      expect(m.image, isA<MemoryImage>());
    });

    testWidgets('shows the rule emoji without a photo', (tester) async {
      await tester.pumpWidget(_result(const ResultArgs(scan: bananaScan)));
      await tester.pumpAndSettle();
      final m = tester.widget<Medallion>(
        find.byKey(const ValueKey('result-medallion')),
      );
      expect(m.image, isNull);
      expect(m.emoji, book.byId('food_scraps')!.emoji);
    });
  });

  testWidgets('tapping the TOSS button navigates to /toss with the rule id', (
    tester,
  ) async {
    await tester.pumpWidget(_result(const ResultArgs(scan: batteryScan)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('result-action')));
    await tester.pumpAndSettle();
    expect(find.byType(TossScreen), findsOneWidget);
    expect(find.text(book.byId('battery_lithium')!.name), findsWidgets);
  });

  testWidgets('tapping the card itself also opens the action', (tester) async {
    await tester.pumpWidget(_result(const ResultArgs(scan: batteryScan)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('result-block')));
    await tester.pumpAndSettle();
    expect(find.byType(TossScreen), findsOneWidget);
  });

  testWidgets('tapping the GIVE card navigates to /give with the scan', (
    tester,
  ) async {
    await tester.pumpWidget(_result(const ResultArgs(scan: bananaScan)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('result-row-1')));
    await tester.pumpAndSettle();
    // The food Give view, built from the scan (no pantry from the fake repo).
    expect(find.byType(GiveScreen), findsOneWidget);
    expect(find.text('Bananas'), findsOneWidget);
  });

  testWidgets('tapping the USE button navigates to /use with the scan', (
    tester,
  ) async {
    await tester.pumpWidget(_result(const ResultArgs(scan: bananaScan)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('result-action')));
    await tester.pumpAndSettle();
    expect(find.byType(UseScreen), findsOneWidget);
    expect(find.text('Bananas'), findsWidgets);
  });

  Finder row(String id) => find.byKey(ValueKey('picker-row-$id'));

  Future<void> pick(WidgetTester tester, String id) async {
    await tester.ensureVisible(row(id));
    await tester.pumpAndSettle();
    await tester.tap(row(id));
    await tester.pumpAndSettle();
  }

  testWidgets('offline failure shows offline message and picker', (
    tester,
  ) async {
    await tester.pumpWidget(
      _result(const ResultArgs(failure: ScanFailure.offline)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('result-no-scan')), findsOneWidget);
    expect(find.byKey(const ValueKey('result-banner')), findsOneWidget);
    expect(find.textContaining("Can't reach the scanner"), findsOneWidget);
    expect(find.byType(CategoryPicker), findsOneWidget);
    expect(find.byKey(const ValueKey('result-block')), findsNothing);
    // Banner sits above the search field.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('result-banner'))).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const ValueKey('picker-search'))).dy,
      ),
    );
    expect(find.byType(PebbleGearButton), findsOneWidget);
    expect(find.byType(PebbleBackButton), findsOneWidget);
  });

  testWidgets('banner icon: cloud-off only when offline, info otherwise', (
    tester,
  ) async {
    Finder icon(IconData d) => find.descendant(
      of: find.byKey(const ValueKey('result-banner')),
      matching: find.byIcon(d),
    );

    await tester.pumpWidget(
      _result(const ResultArgs(failure: ScanFailure.offline)),
    );
    await tester.pumpAndSettle();
    expect(icon(Icons.cloud_off_outlined), findsOneWidget);

    for (final f in [ScanFailure.timeout, ScanFailure.unrecognized]) {
      // Unmount first so the router (and its initial extra) is rebuilt.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_result(ResultArgs(failure: f)));
      await tester.pumpAndSettle();
      expect(icon(Icons.cloud_off_outlined), findsNothing, reason: '$f');
      expect(icon(Icons.info_outline), findsOneWidget, reason: '$f');
    }
  });

  testWidgets('banner uses the amber warning tint', (tester) async {
    await tester.pumpWidget(
      _result(const ResultArgs(failure: ScanFailure.offline)),
    );
    await tester.pumpAndSettle();
    final box = tester.widget<Container>(
      find
          .descendant(
            of: find.byKey(const ValueKey('result-banner')),
            matching: find.byType(Container),
          )
          .first,
    );
    expect((box.decoration! as BoxDecoration).color, Tokens.tossTint);
  });

  testWidgets('timeout failure shows the took-too-long message', (
    tester,
  ) async {
    await tester.pumpWidget(
      _result(const ResultArgs(failure: ScanFailure.timeout)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('That took too long'), findsOneWidget);
    expect(find.byType(CategoryPicker), findsOneWidget);
  });

  testWidgets('unrecognized failure shows the could-not-tell message', (
    tester,
  ) async {
    await tester.pumpWidget(
      _result(const ResultArgs(failure: ScanFailure.unrecognized)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining("couldn't tell what that is"), findsOneWidget);
    expect(find.byType(CategoryPicker), findsOneWidget);
  });

  testWidgets('bare "Pick from list" shows no banner, just the picker', (
    tester,
  ) async {
    await tester.pumpWidget(_result(const ResultArgs()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('result-no-scan')), findsOneWidget);
    expect(find.byKey(const ValueKey('result-banner')), findsNothing);
    expect(find.byType(CategoryPicker), findsOneWidget);
    expect(find.text('What is it?'), findsOneWidget);
  });

  testWidgets('picking a rule shows its answer card', (tester) async {
    await tester.pumpWidget(
      _result(const ResultArgs(failure: ScanFailure.offline)),
    );
    await tester.pumpAndSettle();

    await pick(tester, 'battery_lithium');

    expect(find.byKey(const ValueKey('result-no-scan')), findsNothing);
    expect(find.byType(CategoryPicker), findsNothing);
    expect(find.byKey(const ValueKey('result-banner')), findsNothing);
    final rule = book.byId('battery_lithium')!;
    expect(find.text(rule.name), findsOneWidget);
    // Picked by hand: no confidence claim.
    expect(find.text('You picked this'), findsOneWidget);
    expect(find.text("We're pretty sure"), findsNothing);
    final block = find.byKey(const ValueKey('result-block'));
    expect(_cardColor(tester, block), Tokens.toss);
    expect(find.text("Don't put it in the bin"), findsOneWidget);
    expect(find.byKey(const ValueKey('result-row-1')), findsNothing);
  });

  testWidgets('picking a hazardous rule by hand also opens with the warning '
      'tap', (tester) async {
    final calls = _recordHaptics(tester);
    await tester.pumpWidget(_result(const ResultArgs()));
    await tester.pumpAndSettle();
    calls.clear();
    await pick(tester, 'battery_lithium');
    expect(calls, contains('HapticFeedbackType.heavyImpact'));
  });

  testWidgets('picking a food rule shows USE with "Use it up soon" and no '
      'days bar', (tester) async {
    await tester.pumpWidget(_result(const ResultArgs()));
    await tester.pumpAndSettle();

    await pick(tester, 'food_scraps');

    final block = find.byKey(const ValueKey('result-block'));
    expect(_cardColor(tester, block), Tokens.use);
    expect(
      find.descendant(of: block, matching: find.text('Use it up soon')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('days-bar')), findsNothing);
    // Use, then Toss: no Give without a known freshness.
    expect(find.byKey(const ValueKey('result-row-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('result-row-2')), findsNothing);
  });

  testWidgets('picking a non-hazardous object rule gives TOSS only', (
    tester,
  ) async {
    await tester.pumpWidget(_result(const ResultArgs()));
    await tester.pumpAndSettle();
    await pick(tester, 'textile');
    final block = find.byKey(const ValueKey('result-block'));
    expect(_cardColor(tester, block), Tokens.toss);
    expect(find.text("Don't put it in the bin"), findsNothing);
    expect(find.byKey(const ValueKey('hazard-nudges')), findsNothing);
    expect(find.byKey(const ValueKey('result-row-1')), findsNothing);
  });

  testWidgets('a scan the engine cannot use falls back to the picker, and '
      'picking continues', (tester) async {
    const lowConfidence = ScanResult(
      itemName: 'Maybe a battery',
      kind: ItemKind.hazardous,
      categoryId: 'battery_lithium',
      confidence: 0.3,
      condition: Condition.na,
      daysLeft: null,
      reusable: false,
    );
    await tester.pumpWidget(_result(const ResultArgs(scan: lowConfidence)));
    await tester.pumpAndSettle();
    expect(find.byType(CategoryPicker), findsOneWidget);
    await pick(tester, 'battery_lead_acid');
    expect(find.text(book.byId('battery_lead_acid')!.name), findsOneWidget);
    expect(find.byKey(const ValueKey('result-block')), findsOneWidget);
  });

  testWidgets('rule book load failure shows a usable error, no crash', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ruleBookProvider.overrideWith((ref) => throw StateError('no assets')),
          routerProvider.overrideWith((ref) {
            final r = buildRouter(
              initialLocation: '/result',
              initialExtra: const ResultArgs(failure: ScanFailure.offline),
            );
            ref.onDispose(r.dispose);
            return r;
          }),
        ],
        child: const SecondLookApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('result-no-scan')), findsOneWidget);
    expect(find.textContaining("Couldn't load the list"), findsOneWidget);
    expect(find.byType(CategoryPicker), findsNothing);
    // Still a way out.
    expect(find.byType(PebbleBackButton), findsOneWidget);
  });

  testWidgets(
    'a scan with an unknown category falls back to the no-scan state',
    (tester) async {
      const scan = ScanResult(
        itemName: 'Mystery',
        kind: ItemKind.object,
        categoryId: 'does_not_exist',
        confidence: 0.9,
        condition: Condition.good,
        daysLeft: null,
        reusable: true,
      );
      await tester.pumpWidget(_result(const ResultArgs(scan: scan)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('result-no-scan')), findsOneWidget);
    },
  );

  for (final (name, size, scale) in [
    ('320x568 at 1.3x text', const Size(320, 568), 1.3),
    ('280 wide', const Size(280, 800), 1.0),
  ]) {
    testWidgets('long subtitles wrap, ellipsize and do not overflow: $name', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      const scan = ScanResult(
        itemName:
            'A thing with a rather long descriptive name that keeps going',
        kind: ItemKind.object,
        categoryId: 'long_rule',
        confidence: 0.9,
        condition: Condition.good,
        daysLeft: null,
        reusable: true,
      );
      await tester.pumpWidget(
        _result(
          const ResultArgs(scan: scan),
          rules: RuleBook.fromJson(_longRules('long_rule')),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      Text sub(String key) => tester.widget<Text>(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byKey(const ValueKey('option-subtitle')),
        ),
      );
      final tall = sub('result-block');
      expect(tall.maxLines, 4);
      expect(tall.overflow, TextOverflow.ellipsis);
      final slim = sub('result-row-2');
      expect(slim.maxLines, 3);
      expect(slim.overflow, TextOverflow.ellipsis);
    });
  }

  testWidgets('hazardous result fits a small screen at large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(_result(const ResultArgs(scan: batteryScan)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The primary answer is reachable by scrolling.
    await tester.ensureVisible(find.byKey(const ValueKey('result-action')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
