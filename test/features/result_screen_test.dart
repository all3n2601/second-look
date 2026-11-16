import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/app.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/data/scan_api.dart';
import 'package:second_look/features/give/give_screen.dart';
import 'package:second_look/features/result/result_args.dart';
import 'package:second_look/features/toss/toss_screen.dart';
import 'package:second_look/features/use/use_screen.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/theme/tokens.dart';
import 'package:second_look/widgets/stamp_badge.dart';

import '../support/fakes.dart';
import '../support/load_fonts.dart';

Widget _result(ResultArgs args, {RuleBook? rules}) {
  final book = rules ?? loadRuleBook();
  return ProviderScope(
    overrides: [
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
"hazard":"low","guidance":"$long","reuseTip":"$long","kgPerItem":1.0,
"co2ePerItem":1.0,"source":"https://example.com"}]}''';
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('result shows USE block then GIVE and TOSS rows in order for '
      'fresh food', (tester) async {
    await tester.pumpWidget(_result(const ResultArgs(scan: bananaScan)));
    await tester.pumpAndSettle();

    expect(find.text('Bananas'), findsOneWidget);
    expect(find.text('88% sure'), findsOneWidget);

    final block = find.byKey(const ValueKey('result-block'));
    expect(block, findsOneWidget);
    expect(
        find.descendant(of: block, matching: find.byType(StampBadge)),
        findsOneWidget);
    final stamp = tester.widget<StampBadge>(find.descendant(
        of: block, matching: find.byType(StampBadge)));
    expect(stamp.tier, Tier.use);
    expect(find.descendant(of: block, matching: find.text('2 days left')),
        findsOneWidget);
    final decoration = tester
        .widget<DecoratedBox>(find.descendant(
            of: block, matching: find.byType(DecoratedBox)).first)
        .decoration as BoxDecoration;
    expect(decoration.color, Tokens.use);

    final giveY = tester.getTopLeft(find.byKey(const ValueKey('result-row-1'))).dy;
    final tossY = tester.getTopLeft(find.byKey(const ValueKey('result-row-2'))).dy;
    expect(giveY, lessThan(tossY));
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('result-row-1')),
            matching: find.text('Give')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('result-row-2')),
            matching: find.text('Toss')),
        findsOneWidget);
    expect(find.text("Use and Give aren't offered for hazardous items."),
        findsNothing);
  });

  testWidgets('fresh food USE block shows the days bar; none without days_left',
      (tester) async {
    await tester.pumpWidget(_result(const ResultArgs(scan: bananaScan)));
    await tester.pumpAndSettle();
    final block = find.byKey(const ValueKey('result-block'));
    expect(find.descendant(of: block, matching: find.byKey(const ValueKey('days-bar'))),
        findsOneWidget);
    expect(find.descendant(of: block, matching: find.byKey(const ValueKey('days-seg-on'))),
        findsNWidgets(2));
  });

  testWidgets('food USE block without days_left shows no days bar',
      (tester) async {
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

  testWidgets('hazardous and object blocks never show the days bar',
      (tester) async {
    await tester.pumpWidget(_result(const ResultArgs(scan: batteryScan)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('days-bar')), findsNothing);
  });

  testWidgets('hazardous result shows only the TOSS block and the '
      'explanatory note', (tester) async {
    await tester.pumpWidget(_result(const ResultArgs(scan: batteryScan)));
    await tester.pumpAndSettle();

    final stamp = tester.widget<StampBadge>(find.descendant(
        of: find.byKey(const ValueKey('result-block')),
        matching: find.byType(StampBadge)));
    expect(stamp.tier, Tier.toss);
    expect(find.byKey(const ValueKey('result-row-1')), findsNothing);
    expect(find.byKey(const ValueKey('hazard-stripe')), findsOneWidget);
    expect(find.text("Use and Give aren't offered for hazardous items."),
        findsOneWidget);
  });

  testWidgets('tapping the TOSS block navigates to /toss with the rule id',
      (tester) async {
    await tester.pumpWidget(_result(const ResultArgs(scan: batteryScan)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('result-block')));
    await tester.pumpAndSettle();
    expect(find.byType(TossScreen), findsOneWidget);
    expect(find.text(loadRuleBook().byId('battery_lithium')!.name),
        findsWidgets);
  });

  testWidgets('tapping the GIVE row navigates to /give with the scan',
      (tester) async {
    await tester.pumpWidget(_result(const ResultArgs(scan: bananaScan)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('result-row-1')));
    await tester.pumpAndSettle();
    // The food Give view, built from the scan (no pantry from the fake repo).
    expect(find.byType(GiveScreen), findsOneWidget);
    expect(find.text('Bananas'), findsOneWidget);
    expect(find.text('No pantry found nearby'), findsOneWidget);
  });

  testWidgets('tapping the USE block navigates to /use with the scan',
      (tester) async {
    await tester.pumpWidget(_result(const ResultArgs(scan: bananaScan)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('result-block')));
    await tester.pumpAndSettle();
    expect(find.byType(UseScreen), findsOneWidget);
    expect(find.text('Bananas'), findsWidgets);
  });

  testWidgets('no usable scan shows a message and the picker placeholder',
      (tester) async {
    await tester.pumpWidget(_result(
        const ResultArgs(failure: ScanFailure.unrecognized)));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('result-no-scan')), findsOneWidget);
    expect(find.textContaining("couldn't tell what that is"), findsOneWidget);
    expect(find.byKey(const ValueKey('picker-placeholder')), findsOneWidget);
    expect(find.byType(StampBadge), findsNothing);

    await tester.pumpWidget(_result(const ResultArgs()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('picker-placeholder')), findsOneWidget);
  });

  testWidgets('a scan with an unknown category falls back to the no-scan state',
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
  });

  testWidgets('long subtitles wrap, ellipsize, and do not overflow at narrow '
      'width', (tester) async {
    tester.view.physicalSize = const Size(280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const scan = ScanResult(
      itemName: 'A thing with a rather long descriptive name that keeps going',
      kind: ItemKind.object,
      categoryId: 'long_rule',
      confidence: 0.9,
      condition: Condition.good,
      daysLeft: null,
      reusable: true,
    );
    await tester.pumpWidget(_result(const ResultArgs(scan: scan),
        rules: RuleBook.fromJson(_longRules('long_rule'))));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);

    Text sub(String key) => tester.widget<Text>(find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byKey(const ValueKey('option-subtitle'))));
    final tall = sub('result-block');
    expect(tall.maxLines, 4);
    expect(tall.overflow, TextOverflow.ellipsis);
    final slim = sub('result-row-2');
    expect(slim.maxLines, 3);
    expect(slim.overflow, TextOverflow.ellipsis);
  });
}
