import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/data/scan_api.dart';
import 'package:second_look/data/scan_cache.dart';

class MockClient extends Mock implements http.Client {}

class FakeUri extends Fake implements Uri {}

Map<String, dynamic> recipe(String title, [List<Object?>? steps]) => {
  'title': title,
  'steps': steps ?? ['Mash it.', 'Bake it.'],
};

void main() {
  late RuleBook rules;
  late MockClient client;

  setUpAll(() {
    registerFallbackValue(FakeUri());
    rules = RuleBook.fromJson(
      File('assets/disposal_rules.json').readAsStringSync(),
    );
  });

  setUp(() => client = MockClient());

  ScanApi api({
    Uri? recipesEndpoint,
    Duration timeout = const Duration(seconds: 8),
    String endpoint = 'https://example.test/functions/v1/identify',
  }) => ScanApi(
    client: client,
    endpoint: Uri.parse(endpoint),
    recipesEndpoint: recipesEndpoint,
    anonKey: 'test-anon',
    rules: rules,
    cache: InMemoryScanCache(),
    timeout: timeout,
  );

  void stubResponse(Object json, {int status = 200}) {
    when(
      () => client.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenAnswer(
      (_) async => http.Response(
        json is String ? json : jsonEncode(json),
        status,
        headers: {'content-type': 'application/json'},
      ),
    );
  }

  test('recipes parses a valid response into at most 3 Recipe objects', () async {
    stubResponse({
      'recipes': [
        recipe('Banana bread'),
        recipe('French toast', ['Dip.', 'Fry.']),
        recipe('Frozen oats'),
        recipe('A fourth one'),
      ],
    });
    final out = await api().recipes('Bananas', 2);
    expect(out.map((r) => r.title), ['Banana bread', 'French toast', 'Frozen oats']);
    expect(out[1].steps, ['Dip.', 'Fry.']);

    final captured = verify(
      () => client.post(
        captureAny(),
        headers: captureAny(named: 'headers'),
        body: captureAny(named: 'body'),
      ),
    ).captured;
    expect(captured[0].toString(), 'https://example.test/functions/v1/recipes');
    final headers = captured[1] as Map<String, String>;
    expect(headers['Authorization'], 'Bearer test-anon');
    expect(headers['apikey'], 'test-anon');
    expect(headers['Content-Type'], startsWith('application/json'));
    expect(jsonDecode(captured[2] as String), {
      'item_name': 'Bananas',
      'days_left': 2,
    });
  });

  test('days_left null is sent as null', () async {
    stubResponse({'recipes': [recipe('a'), recipe('b')]});
    await api().recipes('Rice', null);
    final sent = verify(
      () => client.post(
        any(),
        headers: any(named: 'headers'),
        body: captureAny(named: 'body'),
      ),
    ).captured.single as String;
    expect(jsonDecode(sent), {'item_name': 'Rice', 'days_left': null});
  });

  test('long item names are cut to 80 characters before sending', () async {
    stubResponse({'recipes': [recipe('a'), recipe('b')]});
    await api().recipes('x' * 200, 1);
    final sent = verify(
      () => client.post(
        any(),
        headers: any(named: 'headers'),
        body: captureAny(named: 'body'),
      ),
    ).captured.single as String;
    expect((jsonDecode(sent)['item_name'] as String).length, 80);
  });

  test('blank item name returns [] without calling the network', () async {
    expect(await api().recipes('   ', 1), isEmpty);
    verifyNever(
      () => client.post(any(),
          headers: any(named: 'headers'), body: any(named: 'body')),
    );
  });

  test('malformed items are skipped, not fatal', () async {
    stubResponse({
      'recipes': [
        recipe('Good'),
        {'title': '', 'steps': ['x']},
        {'title': 5, 'steps': ['x']},
        {'title': 'No steps'},
        {'title': 'Bad steps', 'steps': 'a, b'},
        {'title': 'Mixed steps', 'steps': ['ok', 5, null, '']},
        'string',
        null,
      ],
    });
    final out = await api().recipes('Bananas', 2);
    expect(out.map((r) => r.title), ['Good', 'Mixed steps']);
    expect(out.last.steps, ['ok']);
  });

  group('returns [] and never throws', () {
    test('on HTTP errors', () async {
      for (final status in [400, 401, 403, 405, 413, 429, 500, 502, 503]) {
        stubResponse({'recipes': [recipe('a')]}, status: status);
        expect(await api().recipes('Bananas', 2), isEmpty, reason: '$status');
      }
    });

    test('on malformed or wrong-shaped bodies', () async {
      for (final body in [
        '{not json',
        '[1,2,3]',
        '"x"',
        'null',
        {'recipes': 'nope'},
        {'recipes': {}},
        {'other': []},
        {'recipes': []},
      ]) {
        stubResponse(body);
        expect(await api().recipes('Bananas', 2), isEmpty, reason: '$body');
      }
    });

    test('on timeout', () async {
      when(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => Completer<http.Response>().future);
      final out = await api(
        timeout: const Duration(milliseconds: 20),
      ).recipes('Bananas', 2);
      expect(out, isEmpty);
    });

    test('on SocketException and ClientException', () async {
      for (final error in [
        const SocketException('no route'),
        http.ClientException('boom'),
      ]) {
        when(
          () => client.post(
            any(),
            headers: any(named: 'headers'),
            body: any(named: 'body'),
          ),
        ).thenThrow(error);
        expect(await api().recipes('Bananas', 2), isEmpty);
      }
    });

    test('on ArgumentError (host-less endpoint)', () async {
      when(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenThrow(ArgumentError('No host specified in URI'));
      expect(await api().recipes('Bananas', 2), isEmpty);
    });
  });

  group('session cache', () {
    int posts() => verify(
      () => client.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).callCount;

    test('same (name, days) is served from memory', () async {
      stubResponse({'recipes': [recipe('a'), recipe('b')]});
      final a = api();
      final first = await a.recipes('Bananas', 2);
      final second = await a.recipes('Bananas', 2);
      expect(second.map((r) => r.title), first.map((r) => r.title));
      expect(posts(), 1);
    });

    test('a different name or days left is a different entry', () async {
      stubResponse({'recipes': [recipe('a'), recipe('b')]});
      final a = api();
      await a.recipes('Bananas', 2);
      await a.recipes('Bananas', 1);
      await a.recipes('Bananas', null);
      await a.recipes('Apples', 2);
      expect(posts(), 4);
    });

    test('concurrent identical calls share one request', () async {
      final gate = Completer<http.Response>();
      when(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => gate.future);
      final a = api();
      final f1 = a.recipes('Bananas', 2);
      final f2 = a.recipes('Bananas', 2);
      gate.complete(
        http.Response(jsonEncode({'recipes': [recipe('a'), recipe('b')]}), 200),
      );
      expect((await f1).length, 2);
      expect((await f2).length, 2);
      expect(posts(), 1);
    });

    test('failures are not cached: the next call retries', () async {
      stubResponse('nope', status: 500);
      final a = api();
      expect(await a.recipes('Bananas', 2), isEmpty);
      stubResponse({'recipes': [recipe('a'), recipe('b')]});
      expect((await a.recipes('Bananas', 2)).length, 2);
    });
  });

  group('recipes endpoint', () {
    test('is derived by swapping the last path segment', () {
      expect(
        api().recipesEndpoint.toString(),
        'https://example.test/functions/v1/recipes',
      );
      expect(
        api(endpoint: '/functions/v1/identify').recipesEndpoint.toString(),
        '/functions/v1/recipes',
      );
    });

    test('an unexpected identify endpoint gets a sibling recipes path', () {
      expect(
        api(endpoint: 'https://example.test/x/scan').recipesEndpoint.toString(),
        'https://example.test/x/recipes',
      );
    });

    test('an explicit recipesEndpoint wins', () {
      final a = api(recipesEndpoint: Uri.parse('https://other.test/r'));
      expect(a.recipesEndpoint.toString(), 'https://other.test/r');
    });
  });
}
