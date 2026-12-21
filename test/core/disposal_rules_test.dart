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

  group('emoji and headline', () {
    test('every rule has a non-empty emoji', () {
      for (final r in book.all) {
        expect(r.emoji.trim(), isNotEmpty, reason: r.id);
        // One emoji fits a rounded tile; a long string means text slipped in.
        expect(r.emoji.runes.length, lessThanOrEqualTo(4), reason: r.id);
      }
    });

    test('every rule has a headline of at most 60 characters', () {
      for (final r in book.all) {
        expect(r.headline.trim(), isNotEmpty, reason: r.id);
        expect(r.headline.length, lessThanOrEqualTo(60), reason: r.id);
        expect(r.headline, equals(r.headline.trim()), reason: r.id);
        expect(r.headline, endsWith('.'), reason: r.id);
      }
    });

    test('emoji are unique across all categories', () {
      final seen = <String, String>{};
      for (final r in book.all) {
        final other = seen[r.emoji];
        expect(other, isNull,
            reason: '${r.id} reuses ${r.emoji} from $other');
        seen[r.emoji] = r.id;
      }
    });

    test('missing or non-string emoji and headline parse as empty', () {
      const base = '"id":"x","name":"X","kind":"object","hazard":"h",'
          '"guidance":"g","osmFilter":"","reuseTip":null,"kgPerItem":1,'
          '"co2ePerItem":1,"source":"https://example.com"';
      final absent = RuleBook.fromJson('{"method":"m","rules":[{$base}]}')
          .byId('x')!;
      expect(absent.emoji, isEmpty);
      expect(absent.headline, isEmpty);
      final wrong = RuleBook.fromJson(
              '{"method":"m","rules":[{$base,"emoji":3,"headline":null}]}')
          .byId('x')!;
      expect(wrong.emoji, isEmpty);
      expect(wrong.headline, isEmpty);
    });
  });

  test('every hazardous rule has a non-empty osmFilter', () {
    final hazardous = book.all.where((r) => r.kind == ItemKind.hazardous);
    expect(hazardous, isNotEmpty);
    for (final r in hazardous) {
      expect(r.osmFilter.trim(), isNotEmpty, reason: r.id);
    }
  });

  group('divertsFromTrash', () {
    String json(String extra) => '''
{"method":"m","rules":[{"id":"x","name":"X","kind":"object","hazard":"h",
"guidance":"g","osmFilter":"","reuseTip":null,"kgPerItem":1,"co2ePerItem":1,
"source":"https://example.com"$extra}]}''';

    test('defaults to true when absent', () {
      expect(RuleBook.fromJson(json('')).byId('x')!.divertsFromTrash, isTrue);
    });

    test('parses an explicit false (and true)', () {
      expect(
        RuleBook.fromJson(json(',"divertsFromTrash":false'))
            .byId('x')!
            .divertsFromTrash,
        isFalse,
      );
      expect(
        RuleBook.fromJson(json(',"divertsFromTrash":true'))
            .byId('x')!
            .divertsFromTrash,
        isTrue,
      );
    });

    test('every rule marked false has guidance that sends it to the trash', () {
      final trashBound = book.all.where((r) => !r.divertsFromTrash).toList();
      expect(trashBound, isNotEmpty);
      for (final r in trashBound) {
        expect(
          RegExp(r'trash|garbage', caseSensitive: false).hasMatch(r.guidance),
          isTrue,
          reason: '${r.id} is marked trash-bound but its guidance does not '
              'mention trash',
        );
      }
    });

    test('trash-bound rules have no drop-off search (no mixed signals)', () {
      for (final r in book.all.where((r) => !r.divertsFromTrash)) {
        expect(r.osmFilter, isEmpty,
            reason: '${r.id} lists drop-offs, so a drop-off trip should count');
      }
      expect(book.byId('cooking_oil')!.divertsFromTrash, isTrue);
    });

    test('hazardous and food rules always count as diversions', () {
      for (final r in book.all) {
        if (r.kind != ItemKind.object) {
          expect(r.divertsFromTrash, isTrue, reason: r.id);
        }
      }
    });

    test('the method note says trash-bound items carry zero impact', () {
      expect(book.method.toLowerCase(), contains('zero'));
    });
  });

  test('byId returns null for an unknown id', () {
    expect(book.byId('no_such_category'), isNull);
    expect(book.byId('battery_lithium'), isNotNull);
  });

  test('rulebook has at least 40 categories', () {
    expect(book.all.length, greaterThanOrEqualTo(40));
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
    // A proxy filter is one that is not a recycling:* "accepts this" tag
    // (a pharmacy, police station, gas shop, parts shop). The list is
    // explicit so adding a new proxy rule forces a conscious update here.
    const proxies = {
      'sharps', 'medication', 'propane_cylinder', 'battery_lead_acid',
    };
    final actual = book.all
        .where((r) => r.osmFilter.isNotEmpty && !r.osmFilter.contains('"recycling:'))
        .map((r) => r.id)
        .toSet();
    expect(actual, proxies);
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

  test('rules using the generic recycling:hazardous_waste tag carry a caveat',
      () {
    // That tag only means "accepts some hazardous waste", so those rules must
    // say to call first.
    for (final r in book.all) {
      if (r.osmFilter.contains('"recycling:hazardous_waste"')) {
        expect(r.nearbyCaveat?.trim(), isNotEmpty, reason: r.id);
      }
    }
  });

  test('every category the eval and picker rely on exists, food and hazardous',
      () {
    const required = [
      'produce_fresh', 'bread_baked', 'leftovers_cooked', 'dairy_products',
      'meat_fish', 'glass_container', 'metal_can', 'plastic_container',
      'paper_cardboard', 'pizza_box', 'plastic_film', 'foam_packaging',
      'ceramic_dishware', 'books', 'furniture', 'ewaste_large', 'ink_toner',
      'aerosol_can', 'chemical_household', 'fire_extinguisher',
      'smoke_detector', 'thermometer_mercury', 'mattress', 'bicycle', 'hangers',
    ];
    for (final id in required) {
      expect(book.byId(id), isNotNull, reason: id);
    }
    for (final id in ['produce_fresh', 'bread_baked', 'leftovers_cooked',
        'dairy_products', 'meat_fish']) {
      expect(book.byId(id)!.kind, ItemKind.food, reason: id);
    }
    for (final id in ['aerosol_can', 'chemical_household', 'fire_extinguisher',
        'thermometer_mercury']) {
      expect(book.byId(id)!.kind, ItemKind.hazardous, reason: id);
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
