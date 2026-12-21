import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/features/result/category_picker.dart';
import 'package:second_look/theme/tokens.dart';

import '../support/fakes.dart';
import '../support/load_fonts.dart';

Widget _host(List<DisposalRule> rules, void Function(DisposalRule) onPick) =>
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CategoryPicker(rules: rules, onPick: onPick),
        ),
      ),
    );

DisposalRule _rule(String id, String name, ItemKind kind) => DisposalRule(
  id: id,
  name: name,
  kind: kind,
  hazard: 'low',
  guidance: 'Do it.',
  osmFilter: '',
  reuseTip: null,
  kgPerItem: 1,
  co2ePerItem: 1,
  source: 'https://example.com',
);

Finder _row(String id) => find.byKey(ValueKey('picker-row-$id'));

void main() {
  setUpAll(loadAppFonts);

  final real = loadRuleBook().all;

  testWidgets('picker filters rules by search text', (tester) async {
    await tester.pumpWidget(_host(real, (_) {}));
    expect(_row('battery_lithium'), findsOneWidget);
    expect(_row('textile'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('picker-search')),
      'sharps',
    );
    await tester.pump();
    expect(_row('sharps'), findsOneWidget);
    expect(_row('battery_lithium'), findsNothing);
    expect(_row('textile'), findsNothing);
  });

  testWidgets('search is case-insensitive and also matches the rule id', (
    tester,
  ) async {
    await tester.pumpWidget(_host(real, (_) {}));
    final field = find.byKey(const ValueKey('picker-search'));

    await tester.enterText(field, 'SHARPS');
    await tester.pump();
    expect(_row('sharps'), findsOneWidget);

    await tester.enterText(field, 'ewaste_charger');
    await tester.pump();
    expect(_row('ewaste_charger_cable'), findsOneWidget);
    expect(_row('ewaste_small'), findsNothing);
  });

  testWidgets('search narrows across kinds and drops empty groups', (
    tester,
  ) async {
    await tester.pumpWidget(_host(real, (_) {}));
    expect(find.text('Hazardous'), findsOneWidget);
    expect(find.text('Food'), findsOneWidget);
    expect(find.text('Household items'), findsOneWidget);

    // "batter" matches hazardous and object rules but no food.
    await tester.enterText(
      find.byKey(const ValueKey('picker-search')),
      'batter',
    );
    await tester.pump();
    expect(find.text('Hazardous'), findsOneWidget);
    expect(find.text('Household items'), findsOneWidget);
    expect(find.text('Food'), findsNothing);
    expect(_row('battery_alkaline'), findsOneWidget);
    expect(_row('battery_lithium'), findsOneWidget);
    expect(_row('battery_lead_acid'), findsOneWidget);

    // Only food left: the other headings go away.
    await tester.enterText(
      find.byKey(const ValueKey('picker-search')),
      'scraps',
    );
    await tester.pump();
    expect(find.text('Food'), findsOneWidget);
    expect(find.text('Hazardous'), findsNothing);
    expect(find.text('Household items'), findsNothing);
  });

  testWidgets('words match in any order', (tester) async {
    await tester.pumpWidget(_host(real, (_) {}));
    final field = find.byKey(const ValueKey('picker-search'));

    await tester.enterText(field, 'rechargeable lithium');
    await tester.pump();
    expect(_row('battery_lithium'), findsOneWidget);
    expect(_row('battery_lead_acid'), findsNothing);

    await tester.enterText(field, '  acid   lead ');
    await tester.pump();
    expect(_row('battery_lead_acid'), findsOneWidget);
    expect(_row('battery_lithium'), findsNothing);
  });

  testWidgets('no match shows the empty state and clearing restores the list', (
    tester,
  ) async {
    await tester.pumpWidget(_host(real, (_) {}));
    final field = find.byKey(const ValueKey('picker-search'));

    await tester.enterText(field, 'zzzzzz');
    await tester.pump();
    expect(find.text('No match. Try another word.'), findsOneWidget);
    expect(find.text('Hazardous'), findsNothing);

    await tester.enterText(field, '');
    await tester.pump();
    expect(find.text('No match. Try another word.'), findsNothing);
    expect(_row('battery_lithium'), findsOneWidget);
  });

  testWidgets('groups are headed in sentence case, in order, and skipped '
      'when empty', (tester) async {
    final rules = [
      _rule('a', 'Apple core', ItemKind.food),
      _rule('b', 'Bulb', ItemKind.object),
    ];
    await tester.pumpWidget(_host(rules, (_) {}));
    expect(find.text('Hazardous'), findsNothing);
    expect(find.text('Food'), findsOneWidget);
    expect(find.text('Household items'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Food')).dy,
      lessThan(tester.getTopLeft(find.text('Household items')).dy),
    );
  });

  testWidgets('rows are at least 48 dp tall and carry the rule emoji on a '
      'kind-tinted tile', (tester) async {
    await tester.pumpWidget(_host(real, (_) {}));
    final book = loadRuleBook();
    const expected = {
      'battery_lithium': Tokens.tossTint,
      'food_scraps': Tokens.useTint,
      'textile': Tokens.giveTint,
    };
    for (final MapEntry(key: id, value: tint) in expected.entries) {
      expect(tester.getSize(_row(id)).height, greaterThanOrEqualTo(48));
      final emoji = book.byId(id)!.emoji;
      expect(emoji, isNotEmpty);
      final tile = find.ancestor(
        of: find.descendant(of: _row(id), matching: find.text(emoji)),
        matching: find.byType(Container),
      );
      final colours = tester
          .widgetList<Container>(tile)
          .map((c) => (c.decoration as BoxDecoration?)?.color)
          .whereType<Color>();
      expect(colours, contains(tint), reason: id);
    }
  });

  testWidgets('a rule without an emoji falls back to its kind emoji', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host([_rule('x', 'Mystery thing', ItemKind.hazardous)], (_) {}),
    );
    expect(
      find.descendant(of: _row('x'), matching: find.text('⚠️')),
      findsOneWidget,
    );
  });

  testWidgets('the clear button empties the search and restores the list', (
    tester,
  ) async {
    await tester.pumpWidget(_host(real, (_) {}));
    final field = find.byKey(const ValueKey('picker-search'));
    expect(find.byTooltip('Clear search'), findsNothing);
    await tester.enterText(field, 'sharps');
    await tester.pump();
    expect(_row('textile'), findsNothing);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(_row('textile'), findsOneWidget);
    expect(find.byTooltip('Clear search'), findsNothing);
  });

  testWidgets('tapping a row calls onPick with that rule', (tester) async {
    DisposalRule? picked;
    await tester.pumpWidget(_host(real, (r) => picked = r));
    await tester.tap(_row('battery_lithium'));
    expect(picked?.id, 'battery_lithium');
  });

  testWidgets('field is keyboard friendly: search action, hint, semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(real, (_) {}));
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('picker-search')),
    );
    expect(field.textInputAction, TextInputAction.search);
    expect(find.text('Search items'), findsOneWidget);
    // With 40+ rules the row is below the fold; semantics of off-screen rows
    // are hidden, so scroll it into view first.
    await tester.ensureVisible(_row('food_scraps'));
    await tester.pump();
    expect(
      tester.getSemantics(_row('food_scraps')),
      matchesSemantics(
        label: 'Food scraps',
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('long rule names wrap instead of overflowing', (tester) async {
    tester.view.physicalSize = const Size(280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(real, (_) {}));
    expect(tester.takeException(), isNull);
    final row = _row('battery_lithium');
    expect(tester.getSize(row).height, greaterThan(48));
  });
}
