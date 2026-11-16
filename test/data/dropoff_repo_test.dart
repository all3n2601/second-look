import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/data/dropoff_repo.dart';

class MockClient extends Mock implements http.Client {}

class FakeUri extends Fake implements Uri {}

const _lat = 42.3398;
const _lng = -71.0892;

String _rulesJson() => File('assets/disposal_rules.json').readAsStringSync();
String _fixture() =>
    File('test/fixtures/overpass_batteries.json').readAsStringSync();

const _seedDropoffs = '''
[
  {"name": "Far Battery", "lat": 42.3601, "lng": -71.0589, "address": "1 A St",
   "categories": ["battery_lithium"], "source": "https://example.org/a"},
  {"name": "Near Battery", "lat": 42.3400, "lng": -71.0890, "address": null,
   "categories": ["battery_lithium", "ewaste_small"], "source": "https://example.org/b"},
  {"name": "Paint Only", "lat": 42.3500, "lng": -71.0700, "address": "2 B St",
   "categories": ["paint_oil"], "source": "https://example.org/c"},
  {"name": "Past Event", "lat": 42.3399, "lng": -71.0891, "address": "4 D St",
   "categories": ["propane_cylinder"], "validUntil": "2026-11-21",
   "source": "https://example.org/d"},
  {"name": "Future Event", "lat": 42.3399, "lng": -71.0891, "address": "5 E St",
   "categories": ["sharps"], "validUntil": "2099-01-01",
   "source": "https://example.org/e"},
  {"name": "Permanent Sharps", "lat": 42.3401, "lng": -71.0893, "address": "6 F St",
   "categories": ["sharps"], "source": "https://example.org/f"},
  {"name": "Bad Date", "lat": 42.3399, "lng": -71.0891, "address": "7 G St",
   "categories": ["cooking_oil"], "validUntil": "someday",
   "source": "https://example.org/g"},
  {"name": "Faraway Pantry-less Paint", "lat": 40.7128, "lng": -74.0060,
   "address": "NYC", "categories": ["paint_latex"],
   "source": "https://example.org/h"}
]
''';

const _seedPantries = '''
[
  {"name": "Pantry One", "lat": 42.3410, "lng": -71.0880, "address": "3 C St",
   "categories": ["food_pantry"], "source": "https://example.org/p"}
]
''';

Future<String> _loadAsset(String path) async {
  if (path == 'assets/seed/dropoffs_boston.json') return _seedDropoffs;
  if (path == 'assets/seed/pantries_boston.json') return _seedPantries;
  throw StateError('unexpected asset $path');
}

void main() {
  late MockClient client;
  late RuleBook rules;
  var clock = DateTime(2026, 11, 16);

  setUpAll(() => registerFallbackValue(FakeUri()));

  setUp(() {
    client = MockClient();
    clock = DateTime(2026, 11, 16);
    rules = RuleBook.fromJson(_rulesJson());
  });

  DropOffRepo repo() => DropOffRepo(
        client: client,
        rules: rules,
        loadAsset: _loadAsset,
        now: () => clock,
      );

  void stubPost(Future<http.Response> Function() answer) {
    when(
      () => client.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) => answer());
  }

  test('buildOverpassQuery embeds filter, radius, and coordinates', () {
    final q = buildOverpassQuery(
      '["amenity"="recycling"]["recycling:batteries"="yes"]',
      42.34,
      -71.09,
      5000,
    );
    expect(q, contains('["amenity"="recycling"]["recycling:batteries"="yes"]'));
    expect(q, contains('around:5000,42.340,-71.090'));
    expect(q, contains('[out:json][timeout:4];'));
    expect(q, contains('out center;'));
  });

  test('buildOverpassQuery rounds the point to 3 decimals (about 100 m)', () {
    final q = buildOverpassQuery('["amenity"="recycling"]', 42.358123, -71.089577, 5000);
    expect(q, contains('around:5000,42.358,-71.090'));
    expect(q, isNot(contains('42.3581')));
    expect(q, isNot(contains('71.0895')));
  });

  test('the Overpass request carries the rounded point but distances use the '
      'exact one', () async {
    String? sentBody;
    when(
      () => client.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((inv) async {
      sentBody = ((inv.namedArguments[#body]) as Map)['data'] as String;
      return http.Response(_fixture(), 200);
    });
    final out = await repo().nearest('battery_lithium', 42.358123, -71.089577);
    expect(sentBody, contains('around:5000,42.358,-71.090'));
    expect(sentBody, isNot(contains('42.358123')));
    expect(out, isNotEmpty);
    // Distance is measured from the exact device point, not the rounded one.
    for (final d in out) {
      expect(
        d.distanceMeters,
        closeTo(haversineMeters(42.358123, -71.089577, d.lat, d.lng), 1e-6),
      );
    }
  });

  test(
    'parseOverpass sorts nearest first and skips elements without lat/lon',
    () {
      final out = parseOverpass(_fixture(), _lat, _lng);
      expect(out.map((d) => d.name), ['Near Way Store', 'Far Recycler']);
      expect(out.first.distanceMeters, lessThan(out.last.distanceMeters));
      expect(out.last.address, '10 Main St, Boston');
      expect(out.first.address, isNull);
      expect(out.first.source, 'OpenStreetMap');
    },
  );

  test('nearest uses Overpass results when available', () async {
    stubPost(() async => http.Response(_fixture(), 200));
    final out = await repo().nearest('battery_lithium', _lat, _lng);
    expect(out.map((d) => d.name), ['Near Way Store', 'Far Recycler']);
    final captured = verify(
      () => client.post(
        captureAny(),
        headers: captureAny(named: 'headers'),
        body: captureAny(named: 'body'),
      ),
    ).captured;
    expect(
      (captured[0] as Uri).toString(),
      'https://overpass-api.de/api/interpreter',
    );
    expect((captured[1] as Map)['User-Agent'], isNotEmpty);
    expect((captured[2] as Map)['data'], contains('recycling:batteries'));
  });

  test('falls back to seed on timeout', () async {
    stubPost(() => Completer<http.Response>().future);
    final out = await repo().nearest('battery_lithium', _lat, _lng);
    expect(out.map((d) => d.name), ['Near Battery', 'Far Battery']);
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('falls back to seed on malformed JSON', () async {
    stubPost(() async => http.Response('<html>busy</html>', 200));
    final out = await repo().nearest('battery_lithium', _lat, _lng);
    expect(out.map((d) => d.name), ['Near Battery', 'Far Battery']);
  });

  test('falls back to seed on non-200 and on thrown error', () async {
    stubPost(() async => http.Response('', 429));
    expect((await repo().nearest('battery_lithium', _lat, _lng)).length, 2);
    stubPost(() async => throw const SocketException('offline'));
    expect((await repo().nearest('battery_lithium', _lat, _lng)).length, 2);
  });

  test('falls back to seed on empty Overpass result', () async {
    stubPost(() async => http.Response('{"elements": []}', 200));
    final out = await repo().nearest('battery_lithium', _lat, _lng);
    expect(out.map((d) => d.name), ['Near Battery', 'Far Battery']);
    expect(out.first.source, 'https://example.org/b');
  });

  test('respects limit', () async {
    stubPost(() async => http.Response('{"elements": []}', 200));
    final out = await repo().nearest('battery_lithium', _lat, _lng, limit: 1);
    expect(out.length, 1);
  });

  test('empty osmFilter skips Overpass and uses seed', () async {
    final emptyRule = rules.all.firstWhere((r) => r.osmFilter.isEmpty);
    await repo().nearest(emptyRule.id, _lat, _lng);
    verifyNever(
      () => client.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    );
  });

  test('returns empty list when seed has nothing for the key', () async {
    stubPost(() async => http.Response('{"elements": []}', 200));
    expect(await repo().nearest('vape_ecig', _lat, _lng), isEmpty);
    expect(await repo().nearest('not_a_rule', _lat, _lng), isEmpty);
  });

  test('pantry key returns pantries only', () async {
    stubPost(() async => http.Response('{"elements": []}', 200));
    final out = await repo().nearest(kPantryKey, _lat, _lng);
    expect(out.map((d) => d.name), ['Pantry One']);
    final body =
        verify(
              () => client.post(
                any(),
                headers: any(named: 'headers'),
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as Map;
    expect(body['data'], contains('food_bank'));
  });

  group('seed expiry (validUntil)', () {
    setUp(() => stubPost(() async => http.Response('{"elements": []}', 200)));

    test('entry with a future validUntil is returned', () async {
      final out = await repo().nearest('sharps', _lat, _lng);
      expect(out.map((d) => d.name), ['Future Event', 'Permanent Sharps']);
    });

    test('entry is still valid on its last day', () async {
      clock = DateTime(2026, 11, 21, 23, 59);
      final out = await repo().nearest('propane_cylinder', _lat, _lng);
      expect(out.map((d) => d.name), ['Past Event']);
    });

    test('entry with a past validUntil is skipped', () async {
      clock = DateTime(2026, 11, 22);
      expect(await repo().nearest('propane_cylinder', _lat, _lng), isEmpty);
    });

    test('entry without validUntil never expires', () async {
      clock = DateTime(2099, 12, 31);
      final out = await repo().nearest('battery_lithium', _lat, _lng);
      expect(out.map((d) => d.name), ['Near Battery', 'Far Battery']);
    });

    test('unparseable validUntil is treated as expired', () async {
      expect(await repo().nearest('cooking_oil', _lat, _lng), isEmpty);
    });
  });

  test('seed ignores entries farther than 50 km', () async {
    stubPost(() async => http.Response('{"elements": []}', 200));
    // paint_latex only has a New York entry in the fixture seed; from Boston
    // that is ~306 km away, from New York it is right here.
    expect(await repo().nearest('paint_latex', _lat, _lng), isEmpty);
    final nyc = await repo().nearest('paint_latex', 40.7130, -74.0058);
    expect(nyc.map((d) => d.name), ['Faraway Pantry-less Paint']);
  });

  group('parseOverpass details', () {
    String one(Map<String, dynamic> tags) => jsonEncode({
          'elements': [
            {'type': 'node', 'id': 1, 'lat': 42.34, 'lon': -71.09, 'tags': tags}
          ]
        });

    test('name falls back to operator, then brand, then a default', () {
      expect(parseOverpass(one({'operator': 'City DPW'}), _lat, _lng).single.name,
          'City DPW');
      expect(parseOverpass(one({'brand': 'Acme'}), _lat, _lng).single.name,
          'Acme');
      expect(
          parseOverpass(one({'name': 'Real', 'operator': 'X', 'brand': 'Y'}),
                  _lat, _lng)
              .single
              .name,
          'Real');
      expect(parseOverpass(one({}), _lat, _lng).single.name,
          'Drop-off location');
      expect(parseOverpass(one({'name': '  '}), _lat, _lng).single.name,
          'Drop-off location');
    });

    test('addr:full wins over assembled address parts', () {
      final out = parseOverpass(
          one({
            'addr:full': '1 Full Address Way, Boston',
            'addr:housenumber': '9',
            'addr:street': 'Other St',
          }),
          _lat,
          _lng);
      expect(out.single.address, '1 Full Address Way, Boston');
    });

    test('street without number and city only are handled', () {
      expect(
          parseOverpass(one({'addr:street': 'Main St'}), _lat, _lng)
              .single
              .address,
          'Main St');
      expect(
          parseOverpass(one({'addr:city': 'Boston'}), _lat, _lng).single.address,
          'Boston');
    });
  });

  group('haversineMeters', () {
    test('one degree of latitude is about 111.195 km', () {
      expect(haversineMeters(0, 0, 1, 0), closeTo(111195, 5));
    });

    test('Boston to New York City is about 306 km', () {
      // 42.3601,-71.0589 to 40.7128,-74.0060; independently computed.
      expect(haversineMeters(42.3601, -71.0589, 40.7128, -74.0060),
          closeTo(306000, 2000));
    });

    test('same point is zero', () {
      expect(haversineMeters(42.3, -71.0, 42.3, -71.0), 0);
    });
  });

  group('shipped seed files', () {
    final ruleIds = RuleBook.fromJson(_rulesJson()).all
        .map((r) => r.id)
        .toSet();

    for (final path in [
      'assets/seed/dropoffs_boston.json',
      'assets/seed/pantries_boston.json',
    ]) {
      test('$path is valid and sourced', () {
        final list = jsonDecode(File(path).readAsStringSync()) as List;
        expect(list, isNotEmpty);
        for (final e in list.cast<Map<String, dynamic>>()) {
          final name = e['name'];
          expect(
            (e['source'] as String?) ?? '',
            startsWith('https://'),
            reason: '$name source',
          );
          final lat = (e['lat'] as num).toDouble();
          final lng = (e['lng'] as num).toDouble();
          expect(lat, inInclusiveRange(42.20, 42.45), reason: '$name lat');
          expect(lng, inInclusiveRange(-71.25, -70.95), reason: '$name lng');
          expect((e['name'] as String).trim(), isNotEmpty);
          final cats = (e['categories'] as List).cast<String>();
          expect(cats, isNotEmpty, reason: '$name categories');
          for (final c in cats) {
            expect(
              ruleIds.contains(c) || c == kPantryKey,
              isTrue,
              reason: '$name unknown category $c',
            );
          }
        }
      });
    }

    test('no duplicate entries across or within seed files', () {
      final seen = <String>{};
      for (final path in [
        'assets/seed/dropoffs_boston.json',
        'assets/seed/pantries_boston.json'
      ]) {
        final list = (jsonDecode(File(path).readAsStringSync()) as List)
            .cast<Map<String, dynamic>>();
        for (final e in list) {
          final key = '${e['name']}|${e['address']}'.toLowerCase();
          expect(seen.add(key), isTrue, reason: 'duplicate $key');
        }
      }
    });

    test('validUntil, when present, is a parseable ISO date', () {
      final drops = (jsonDecode(
                  File('assets/seed/dropoffs_boston.json').readAsStringSync())
              as List)
          .cast<Map<String, dynamic>>();
      for (final e in drops.where((e) => e.containsKey('validUntil'))) {
        expect(DateTime.tryParse(e['validUntil'] as String), isNotNull,
            reason: '${e['name']} validUntil');
      }
    });

    test('pantries file only holds pantries; non-expiring dropoffs cover key hazards', () {
      final pantries = jsonDecode(
        File('assets/seed/pantries_boston.json').readAsStringSync(),
      ) as List;
      expect(pantries.length, greaterThanOrEqualTo(5));
      for (final e in pantries.cast<Map<String, dynamic>>()) {
        expect(e['categories'], [kPantryKey]);
      }
      final drops = (jsonDecode(
        File('assets/seed/dropoffs_boston.json').readAsStringSync(),
      ) as List).cast<Map<String, dynamic>>();
      expect(drops.length, greaterThanOrEqualTo(10));
      // Only entries with no validUntil count: if the sole entry providing a
      // category were an expiring one, this test would fail. paint_oil is
      // deliberately not required (only the dated Zero Waste Day offers it).
      final cats = drops
          .where((e) => !e.containsKey('validUntil'))
          .expand((e) => (e['categories'] as List))
          .toSet();
      expect(
        cats,
        containsAll(['battery_lithium', 'bulb_cfl', 'ewaste_small']),
      );
    });
  });
}
