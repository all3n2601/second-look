import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/core/decision_engine.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/core/models.dart';

DisposalRule rule({
  ItemKind kind = ItemKind.object,
  String? reuseTip = 'Keep it in a drawer as a spare.',
  String guidance = 'Put it in the trash. Do not recycle it.',
  double co2e = 10,
  double kg = 2,
  bool divertsFromTrash = true,
}) =>
    DisposalRule(
      id: 'test_rule',
      name: 'Test rule',
      kind: kind,
      hazard: 'none',
      guidance: guidance,
      osmFilter: '',
      reuseTip: reuseTip,
      kgPerItem: kg,
      co2ePerItem: co2e,
      source: 'https://example.com',
      divertsFromTrash: divertsFromTrash,
    );

ScanResult scan({
  ItemKind kind = ItemKind.object,
  double confidence = 0.9,
  Condition condition = Condition.good,
  int? daysLeft,
  bool reusable = true,
}) =>
    ScanResult(
      itemName: 'Thing',
      kind: kind,
      categoryId: 'test_rule',
      confidence: confidence,
      condition: condition,
      daysLeft: daysLeft,
      reusable: reusable,
    );

List<Tier> tiers(List<ActionOption> o) => o.map((e) => e.tier).toList();

void main() {
  test('hazardous yields only toss', () {
    final out = decide(
      scan(kind: ItemKind.hazardous, reusable: true),
      rule(kind: ItemKind.hazardous),
    );
    expect(tiers(out), [Tier.toss]);
  });

  test('food with 3 days left yields use, give, toss in order', () {
    final out = decide(
      scan(kind: ItemKind.food, daysLeft: 3, condition: Condition.na),
      rule(kind: ItemKind.food, reuseTip: null),
    );
    expect(tiers(out), [Tier.use, Tier.give, Tier.toss]);
    expect(out[0].subtitle, '3 days left');
  });

  test('food with 0 days left omits give', () {
    final out = decide(
      scan(kind: ItemKind.food, daysLeft: 0),
      rule(kind: ItemKind.food, reuseTip: null),
    );
    expect(tiers(out), [Tier.use, Tier.toss]);
    expect(out[0].subtitle, 'Use today');
  });

  test('spoiled food (days_left -1) yields only toss', () {
    final out = decide(
      scan(kind: ItemKind.food, daysLeft: -1),
      rule(kind: ItemKind.food, reuseTip: null),
    );
    expect(tiers(out), [Tier.toss]);
  });

  test('food with null days_left yields use, toss', () {
    final out = decide(
      scan(kind: ItemKind.food, daysLeft: null),
      rule(kind: ItemKind.food, reuseTip: null),
    );
    expect(tiers(out), [Tier.use, Tier.toss]);
    expect(out[0].subtitle, 'Use it up soon');
  });

  test('food with 1 day left uses singular wording', () {
    final out = decide(
      scan(kind: ItemKind.food, daysLeft: 1),
      rule(kind: ItemKind.food, reuseTip: null),
    );
    expect(out[0].subtitle, '1 day left');
  });

  test('reusable object in good condition with reuseTip yields use, give, toss',
      () {
    final out = decide(scan(), rule());
    expect(tiers(out), [Tier.use, Tier.give, Tier.toss]);
    expect(out[0].subtitle, 'Keep it in a drawer as a spare.');
  });

  test('fair condition also qualifies', () {
    final out = decide(scan(condition: Condition.fair), rule());
    expect(tiers(out), [Tier.use, Tier.give, Tier.toss]);
  });

  test('reusable object without reuseTip yields give, toss', () {
    final out = decide(scan(), rule(reuseTip: null));
    expect(tiers(out), [Tier.give, Tier.toss]);
  });

  test('object in poor condition yields only toss', () {
    final out = decide(scan(condition: Condition.poor), rule());
    expect(tiers(out), [Tier.toss]);
  });

  test('non-reusable object yields only toss', () {
    final out = decide(scan(reusable: false), rule());
    expect(tiers(out), [Tier.toss]);
  });

  test('confidence 0.59 yields empty, 0.6 yields actions', () {
    expect(kMinConfidence, 0.6);
    expect(decide(scan(confidence: 0.59), rule()), isEmpty);
    expect(decide(scan(confidence: 0.6), rule()), isNotEmpty);
  });

  test('unknown kind or null rule yields empty', () {
    expect(decide(scan(kind: ItemKind.unknown), rule()), isEmpty);
    expect(decide(scan(), null), isEmpty);
  });

  test('titles and subtitles are exact', () {
    final out = decide(scan(), rule());
    expect(out.map((e) => e.title).toList(), ['Use', 'Give', 'Toss']);
    expect(out[1].subtitle, 'Pass it on to someone who can use it');
    expect(out[2].subtitle, 'Put it in the trash.');
  });

  test('toss subtitle is the first sentence of guidance', () {
    final out = decide(
      scan(condition: Condition.poor),
      rule(guidance: 'Never put these in trash! Take them to a drop-off.'),
    );
    expect(out.single.subtitle, 'Never put these in trash!');
  });

  test('toss subtitle keeps whole guidance when it has one sentence', () {
    final out = decide(
      scan(condition: Condition.poor),
      rule(guidance: 'Rinse and recycle'),
    );
    expect(out.single.subtitle, 'Rinse and recycle');
  });

  test('impactFor applies tier factors 1.0 / 0.8 / 0.3', () {
    final r = rule(co2e: 10, kg: 2);
    expect(impactFor(Tier.use, r).co2eKg, closeTo(10, 1e-9));
    expect(impactFor(Tier.give, r).co2eKg, closeTo(8, 1e-9));
    expect(impactFor(Tier.toss, r).co2eKg, closeTo(3, 1e-9));
    expect(impactFor(Tier.give, r).kg, 2);
  });

  group('trash-bound rules (divertsFromTrash: false)', () {
    final trash = rule(co2e: 10, kg: 2, divertsFromTrash: false);

    test('Toss counts zero kg and zero CO2e', () {
      final i = impactFor(Tier.toss, trash);
      expect(i.kg, 0);
      expect(i.co2eKg, 0);
    });

    test('Use and Give are unaffected', () {
      expect(impactFor(Tier.use, trash).kg, 2);
      expect(impactFor(Tier.use, trash).co2eKg, closeTo(10, 1e-9));
      expect(impactFor(Tier.give, trash).kg, 2);
      expect(impactFor(Tier.give, trash).co2eKg, closeTo(8, 1e-9));
    });

    test('a diverting rule still counts on Toss', () {
      final i = impactFor(Tier.toss, rule(co2e: 10, kg: 2));
      expect(i.kg, 2);
      expect(i.co2eKg, closeTo(3, 1e-9));
    });
  });
}
