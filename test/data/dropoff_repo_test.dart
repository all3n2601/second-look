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
   "categories": ["paint_oil"], "source": "https://example.org/c"}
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

  setUpAll(() => registerFallbackValue(FakeUri()));

  setUp(() {
    client = MockClient();
    rules = RuleBook.fromJson(_rulesJson());
  });

  DropOffRepo repo() =>
      DropOffRepo(client: client, rules: rules, loadAsset: _loadAsset);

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
    expect(q, contains('around:5000,42.34,-71.09'));
    expect(q, contains('[out:json]'));
    expect(q, contains('out center;'));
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
    expect(await repo().nearest('propane_cylinder', _lat, _lng), isEmpty);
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

    test('pantries file only holds pantries; dropoffs cover hazardous set', () {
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
      final cats = drops.expand((e) => (e['categories'] as List)).toSet();
      expect(
        cats,
        containsAll([
          'battery_lithium',
          'bulb_cfl',
          'paint_oil',
          'ewaste_small',
        ]),
      );
    });
  });
}
