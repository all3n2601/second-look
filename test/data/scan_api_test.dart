import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/data/scan_api.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/jpeg_fixtures.dart';

class MockClient extends Mock implements http.Client {}

class FakeUri extends Fake implements Uri {}

Uint8List makeJpeg(int w, int h, {bool noisy = false}) {
  final image = img.Image(width: w, height: h);
  final rnd = Random(7);
  for (final p in image) {
    if (noisy) {
      p
        ..r = rnd.nextInt(256)
        ..g = rnd.nextInt(256)
        ..b = rnd.nextInt(256);
    } else {
      p
        ..r = p.x % 256
        ..g = p.y % 256
        ..b = 90;
    }
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 95));
}

Map<String, dynamic> body({
  String name = 'AA battery',
  String kind = 'hazardous',
  String category = 'battery_alkaline',
  double confidence = 0.9,
}) => {
  'item_name': name,
  'kind': kind,
  'category_id': category,
  'confidence': confidence,
  'condition': 'n/a',
  'days_left': null,
  'reusable': false,
};

void main() {
  late RuleBook rules;
  late MockClient client;
  late InMemoryScanCache cache;
  late Uint8List jpeg;

  setUpAll(() {
    registerFallbackValue(FakeUri());
    rules = RuleBook.fromJson(
      File('assets/disposal_rules.json').readAsStringSync(),
    );
    jpeg = makeJpeg(64, 48);
  });

  setUp(() {
    client = MockClient();
    cache = InMemoryScanCache();
  });

  ScanApi api() => ScanApi(
    client: client,
    endpoint: Uri.parse('https://example.test/identify'),
    anonKey: 'test-anon',
    rules: rules,
    cache: cache,
    downscaler: (b) async => downscaleJpeg(b),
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

  test('valid known-category response yields a result', () async {
    stubResponse(body());
    final out = await api().identify(jpeg);
    expect(out.failure, isNull);
    expect(out.result?.categoryId, 'battery_alkaline');
    expect(out.result?.kind, ItemKind.hazardous);

    final captured = verify(
      () => client.post(
        any(),
        headers: captureAny(named: 'headers'),
        body: captureAny(named: 'body'),
      ),
    ).captured;
    final headers = captured[0] as Map<String, String>;
    expect(headers['Authorization'], 'Bearer test-anon');
    expect(headers['apikey'], 'test-anon');
    expect(headers['Content-Type'], startsWith('application/json'));
    final sent = jsonDecode(captured[1] as String) as Map<String, dynamic>;
    expect(sent['mime'], 'image/jpeg');
    expect(sent['image_base64'], isA<String>());
  });

  test('an empty or blank item_name falls back to the rule name', () async {
    final ruleName = rules.byId('battery_alkaline')!.name;
    for (final blank in ['', '   ']) {
      cache = InMemoryScanCache();
      stubResponse(body(name: blank));
      final out = await api().identify(jpeg);
      expect(out.result?.itemName, ruleName, reason: 'name "$blank"');
      // The cached copy carries the fallback too.
      final cached = await cache.recent(limit: 1);
      expect(cached.single.itemName, ruleName);
    }
  });

  test('a real item_name is kept', () async {
    stubResponse(body(name: 'Duracell AA'));
    expect((await api().identify(jpeg)).result?.itemName, 'Duracell AA');
  });

  test('confidence below 0.6 yields failure unrecognized', () async {
    stubResponse(body(confidence: 0.59));
    final out = await api().identify(jpeg);
    expect(out.result, isNull);
    expect(out.failure, ScanFailure.unrecognized);
    expect(await cache.recent(), isEmpty);
  });

  test('confidence exactly 0.6 is usable', () async {
    stubResponse(body(confidence: 0.6));
    expect((await api().identify(jpeg)).result, isNotNull);
  });

  test('kind unknown yields unrecognized', () async {
    stubResponse(body(kind: 'unknown', category: 'battery_alkaline'));
    expect((await api().identify(jpeg)).failure, ScanFailure.unrecognized);
  });

  test('safe-unknown body yields unrecognized', () async {
    stubResponse({
      'item_name': '',
      'kind': 'unknown',
      'category_id': 'unknown',
      'confidence': 0,
      'condition': 'n/a',
      'days_left': null,
      'reusable': false,
    });
    expect((await api().identify(jpeg)).failure, ScanFailure.unrecognized);
  });

  test('category_id not in rulebook yields unrecognized', () async {
    stubResponse(body(category: 'made_up_category'));
    final out = await api().identify(jpeg);
    expect(out.failure, ScanFailure.unrecognized);
    expect(await cache.recent(), isEmpty);
  });

  test('malformed JSON yields unrecognized', () async {
    stubResponse('{not json');
    expect((await api().identify(jpeg)).failure, ScanFailure.unrecognized);
  });

  test('JSON of the wrong shape yields unrecognized', () async {
    stubResponse('[1,2,3]');
    expect((await api().identify(jpeg)).failure, ScanFailure.unrecognized);
    stubResponse({'item_name': 5});
    expect((await api().identify(jpeg)).failure, ScanFailure.unrecognized);
  });

  // Bad request or oversize image: the picture itself is the problem.
  for (final status in [400, 404, 413, 422]) {
    test('HTTP $status yields unrecognized', () async {
      stubResponse(body(), status: status);
      expect((await api().identify(jpeg)).failure, ScanFailure.unrecognized);
    });
  }

  // Auth rejected (for example a publishable key against verify_jwt), rate
  // limited or a server error: the scanner is unavailable, not the photo.
  for (final status in [401, 403, 429, 500, 502, 503]) {
    test('HTTP $status yields offline (backend unavailable)', () async {
      stubResponse(body(), status: status);
      expect((await api().identify(jpeg)).failure, ScanFailure.offline);
    });
  }

  test('timeout yields failure timeout when no cache entry', () async {
    when(
      () => client.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) => Completer<http.Response>().future);
    final a = ScanApi(
      client: client,
      endpoint: Uri.parse('https://example.test/identify'),
      anonKey: 'k',
      rules: rules,
      cache: cache,
      timeout: const Duration(milliseconds: 20),
      downscaler: (b) async => downscaleJpeg(b),
    );
    final out = await a.identify(jpeg);
    expect(out.result, isNull);
    expect(out.failure, ScanFailure.timeout);
  });

  test('socket error yields offline when no cache entry', () async {
    when(
      () => client.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenThrow(const SocketException('no route'));
    expect((await api().identify(jpeg)).failure, ScanFailure.offline);
  });

  test(
    'unexpected error (ArgumentError) yields offline and does not throw',
    () async {
      when(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenThrow(ArgumentError('No host specified in URI'));
      final out = await api().identify(jpeg);
      expect(out.result, isNull);
      expect(out.failure, ScanFailure.offline);
    },
  );

  test('ClientException yields offline', () async {
    when(
      () => client.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    ).thenThrow(http.ClientException('boom'));
    expect((await api().identify(jpeg)).failure, ScanFailure.offline);
  });

  test(
    'same image after a failure returns cached result without network',
    () async {
      stubResponse(body());
      final a = api();
      final first = await a.identify(jpeg);
      expect(first.result, isNotNull);

      clearInteractions(client);
      when(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      ).thenThrow(const SocketException('offline now'));
      final second = await a.identify(jpeg);
      expect(second.failure, isNull);
      expect(second.result?.categoryId, 'battery_alkaline');
      verifyNever(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: any(named: 'body'),
        ),
      );
    },
  );

  test('request body contains downscaled image under 1.5MB', () async {
    final big = makeJpeg(3000, 2000, noisy: true);
    expect(big.length, greaterThan(1500000));
    stubResponse(body());
    await api().identify(big);

    final captured = verify(
      () => client.post(
        any(),
        headers: any(named: 'headers'),
        body: captureAny(named: 'body'),
      ),
    ).captured;
    final sent = jsonDecode(captured.single as String) as Map<String, dynamic>;
    final bytes = base64Decode(sent['image_base64'] as String);
    expect(bytes.length, lessThan(1500000));
    final decoded = img.decodeJpg(bytes)!;
    expect(max(decoded.width, decoded.height), lessThanOrEqualTo(1024));
  });

  test('small image is not upscaled', () {
    final out = img.decodeJpg(downscaleJpeg(makeJpeg(200, 100)))!;
    expect(out.width, 200);
    expect(out.height, 100);
  });

  group('scan photo privacy', () {
    test('downscaleJpeg strips EXIF including GPS, and resizes', () {
      final input = jpegWithGps(2000, 1000);

      // Precondition: the fixture really carries GPS.
      final before = img.decodeJpg(input)!;
      expect(before.exif.gpsIfd.containsKey(0x0002), isTrue);
      expect(before.exif.gpsIfd.containsKey(0x0004), isTrue);
      expect(hasExifSegment(input), isTrue);

      final out = downscaleJpeg(input);

      expect(hasExifSegment(out), isFalse);
      final after = img.decodeJpg(out)!;
      expect(after.width, 1024);
      expect(after.hasExif && !after.exif.isEmpty, isFalse);
      expect(after.exif.gpsIfd.isEmpty, isTrue);
      expect(after.exif.imageIfd.containsKey(0x010F), isFalse); // Make
    });

    test('downscaleJpeg strips EXIF from a photo that needs no resize', () {
      final out = downscaleJpeg(jpegWithGps(200, 100));
      expect(hasExifSegment(out), isFalse);
      expect(img.decodeJpg(out)!.exif.gpsIfd.isEmpty, isTrue);
    });

    test('the body sent to identify carries no GPS', () async {
      stubResponse(body());
      await api().identify(jpegWithGps(1500, 900));
      final captured = verify(
        () => client.post(
          any(),
          headers: any(named: 'headers'),
          body: captureAny(named: 'body'),
        ),
      ).captured;
      final sent =
          jsonDecode(captured.single as String) as Map<String, dynamic>;
      final bytes = base64Decode(sent['image_base64'] as String);
      expect(hasExifSegment(Uint8List.fromList(bytes)), isFalse);
      expect(img.decodeJpg(bytes)!.exif.gpsIfd.isEmpty, isTrue);
    });
  });

  test('hash is stable sha256 hex of the downscaled bytes', () {
    final h = hashBytes(downscaleJpeg(jpeg));
    expect(h, hasLength(64));
    expect(h, hashBytes(downscaleJpeg(jpeg)));
  });

  test('undecodable bytes yield unrecognized without network', () async {
    final out = await api().identify(Uint8List.fromList([1, 2, 3]));
    expect(out.failure, ScanFailure.unrecognized);
    verifyNever(
      () => client.post(
        any(),
        headers: any(named: 'headers'),
        body: any(named: 'body'),
      ),
    );
  });

  group('SqfliteScanCache', () {
    late SqfliteScanCache sq;

    setUpAll(sqfliteFfiInit);

    setUp(() async {
      sq = SqfliteScanCache(
        databaseFactory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
    });

    tearDown(() => sq.close());

    ScanResult r(String id, ItemKind kind) =>
        ScanResult.fromJson(body(category: id, kind: kind.name));

    test('put/get roundtrip and miss', () async {
      expect(await sq.get('h1'), isNull);
      await sq.put('h1', r('battery_alkaline', ItemKind.hazardous));
      final got = await sq.get('h1');
      expect(got?.categoryId, 'battery_alkaline');
      expect(got?.confidence, 0.9);
    });

    test('recent is newest first and honors limit', () async {
      await sq.put('a', r('a', ItemKind.object));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await sq.put('b', r('b', ItemKind.object));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await sq.put('c', r('c', ItemKind.object));
      expect((await sq.recent()).map((e) => e.categoryId), ['c', 'b', 'a']);
      expect((await sq.recent(limit: 2)).map((e) => e.categoryId), ['c', 'b']);
    });

    test('re-putting a hash replaces and refreshes it', () async {
      await sq.put('a', r('a', ItemKind.object));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await sq.put('b', r('b', ItemKind.object));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await sq.put('a', r('a2', ItemKind.object));
      expect((await sq.recent()).map((e) => e.categoryId), ['a2', 'b']);
    });

    test('hazardousScanCount counts only hazardous', () async {
      await sq.put('a', r('x', ItemKind.hazardous));
      await sq.put('b', r('y', ItemKind.hazardous));
      await sq.put('c', r('z', ItemKind.food));
      expect(await sq.hazardousScanCount(), 2);
    });
  });

  group('InMemoryScanCache', () {
    test('hazardousScanCount and recent order', () async {
      final c = InMemoryScanCache();
      await c.put('a', ScanResult.fromJson(body(category: 'a')));
      await c.put('b', ScanResult.fromJson(body(category: 'b', kind: 'food')));
      expect(await c.hazardousScanCount(), 1);
      expect((await c.recent()).map((e) => e.categoryId), ['b', 'a']);
    });
  });
}
