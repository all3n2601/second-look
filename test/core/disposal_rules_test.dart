import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/core/models.dart';

RuleBook loadBook() =>
    RuleBook.fromJson(File('assets/disposal_rules.json').readAsStringSync());

void main() {
  late RuleBook book;

  setUpAll(() {
    book = loadBook();
  });

  test('rule ids are unique', () {
    final ids = book.all.map((r) => r.id).toList();
    expect(ids.toSet().length, ids.length);
  });

  test('every rule has guidance, source, positive kg and co2e', () {
    for (final r in book.all) {
      expect(r.guidance.trim(), isNotEmpty, reason: r.id);
      expect(r.source, startsWith('https://'), reason: r.id);
      expect(r.kgPerItem, greaterThan(0), reason: r.id);
      expect(r.co2ePerItem, greaterThan(0), reason: r.id);
    }
  });

  test('every hazardous rule has a non-empty osmFilter', () {
    final hazardous = book.all.where((r) => r.kind == ItemKind.hazardous);
    expect(hazardous, isNotEmpty);
    for (final r in hazardous) {
      expect(r.osmFilter.trim(), isNotEmpty, reason: r.id);
    }
  });

  test('byId returns null for an unknown id', () {
    expect(book.byId('no_such_category'), isNull);
    expect(book.byId('battery_lithium'), isNotNull);
  });

  test('rulebook has at least 15 categories', () {
    expect(book.all.length, greaterThanOrEqualTo(15)); // raised to 40 in Task 14
  });

  test('rulebook contains all required ids', () {
    const required = [
      'battery_alkaline', 'battery_lithium', 'battery_lead_acid',
      'ewaste_small', 'ewaste_charger_cable', 'bulb_cfl', 'bulb_led',
      'paint_latex', 'vape_ecig', 'sharps', 'textile', 'propane_cylinder',
      'cooking_oil', 'medication', 'small_appliance', 'food_scraps',
      'food_packaged',
    ];
    for (final id in required) {
      expect(book.byId(id), isNotNull, reason: id);
    }
  });

  test('no rule has ItemKind.unknown (catches a typo in kind)', () {
    for (final r in book.all) {
      expect(r.kind, isNot(ItemKind.unknown), reason: r.id);
    }
  });

  test('nearbyCaveat parses: present on sharps, null where absent', () {
    expect(book.byId('sharps')!.nearbyCaveat, isNotNull);
    expect(book.byId('battery_alkaline')!.nearbyCaveat, isNull);
    expect(book.byId('battery_lithium')!.nearbyCaveat, isNull);
  });

  test('every proxy-filter rule has a non-empty nearbyCaveat', () {
    const proxies = [
      'sharps', 'medication', 'propane_cylinder', 'battery_lead_acid',
    ];
    for (final id in proxies) {
      final c = book.byId(id)!.nearbyCaveat;
      expect(c, isNotNull, reason: id);
      expect(c!.trim(), isNotEmpty, reason: id);
    }
  });

  test('rules whose osmFilter is not a recycling:* tag have a caveat', () {
    for (final r in book.all) {
      if (r.osmFilter.isNotEmpty && !r.osmFilter.contains('"recycling:')) {
        expect(r.nearbyCaveat?.trim(), isNotEmpty, reason: r.id);
      }
    }
  });

  test('ScanResult.fromJson parses the contract', () {
    final s = ScanResult.fromJson({
      'item_name': 'AA batteries',
      'kind': 'hazardous',
      'category_id': 'battery_alkaline',
      'confidence': 0.91,
      'condition': 'n/a',
      'days_left': null,
      'reusable': false,
    });
    expect(s.itemName, 'AA batteries');
    expect(s.kind, ItemKind.hazardous);
    expect(s.categoryId, 'battery_alkaline');
    expect(s.confidence, 0.91);
    expect(s.condition, Condition.na);
    expect(s.daysLeft, isNull);
    expect(s.reusable, isFalse);
    expect(s.toJson()['condition'], 'n/a');
    expect(s.toJson()['days_left'], isNull);
  });

  test('ScanResult round-trips and accepts int confidence and days_left', () {
    final s = ScanResult.fromJson({
      'item_name': 'Yogurt',
      'kind': 'food',
      'category_id': 'food_packaged',
      'confidence': 1,
      'condition': 'good',
      'days_left': 3,
      'reusable': true,
    });
    expect(s.confidence, 1.0);
    expect(s.daysLeft, 3);
    expect(ScanResult.fromJson(s.toJson()).toJson(), s.toJson());
  });
}
