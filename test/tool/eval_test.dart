import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:second_look/core/decision_engine.dart' show kMinConfidence;
import 'package:second_look/data/image_prep.dart';

import '../../tool/eval/eval.dart';
import '../../tool/eval/eval_report.dart';
import '../support/jpeg_fixtures.dart';

const _ids = {'battery_alkaline', 'food_scraps', 'textile', 'sharps'};

EvalResult res(
  String label,
  String? predicted, {
  double confidence = 0.9,
  String kind = 'object',
  int ms = 1000,
  String? error,
  String file = 'f.jpg',
}) => EvalResult(
  file: file,
  label: label,
  latency: Duration(milliseconds: ms),
  kind: error == null ? (predicted == 'unknown' ? 'unknown' : kind) : null,
  categoryId: error == null ? predicted : null,
  confidence: error == null ? confidence : null,
  error: error,
);

EvalReport report(List<EvalResult> r) => EvalReport(r, validIds: _ids);

void main() {
  test('the act threshold equals the app threshold', () {
    expect(kActConfidence, kMinConfidence);
  });

  group('EvalReport', () {
    test('all correct', () {
      final r = report([
        res('textile', 'textile', ms: 1000),
        res('sharps', 'sharps', ms: 3000),
      ]);
      expect(r.top1Accuracy, 1.0);
      expect(r.accuracyWhenActed, 1.0);
      expect(r.fallbackRate, 0.0);
      expect(r.meanLatency, const Duration(milliseconds: 2000));
      expect(r.wrong, isEmpty);
    });

    test('all wrong but confident', () {
      final r = report([
        res('textile', 'sharps'),
        res('sharps', 'food_scraps', kind: 'food'),
      ]);
      expect(r.top1Accuracy, 0.0);
      expect(r.accuracyWhenActed, 0.0);
      expect(r.fallbackRate, 0.0);
      expect(r.wrong, hasLength(2));
    });

    test('mixed: top-1 over all, acted accuracy over confident only', () {
      final r = report([
        res('textile', 'textile', confidence: 0.95), // acted, correct
        res('sharps', 'textile', confidence: 0.8), // acted, wrong
        res('sharps', 'sharps', confidence: 0.4), // fallback, correct
        res('textile', 'unknown', confidence: 0.0), // fallback, wrong
      ]);
      expect(r.top1Accuracy, 0.5); // 2 of 4
      expect(r.accuracyWhenActed, 0.5); // 1 of 2 acted
      expect(r.fallbackRate, 0.5);
      expect(r.actedCount, 2);
      expect(r.wrong.map((w) => w.predictedLabel), ['textile', 'unknown']);
    });

    test('0.6 is acted on, 0.59 is not (boundary matches the app)', () {
      final r = report([
        res('textile', 'textile', confidence: 0.6),
        res('textile', 'textile', confidence: 0.59),
      ]);
      expect(r.fallbackCount, 1);
      expect(r.isFallback(r.results[0]), isFalse);
      expect(r.isFallback(r.results[1]), isTrue);
      // A low-confidence correct answer still counts for top-1.
      expect(r.top1Accuracy, 1.0);
      expect(r.accuracyWhenActed, 1.0);
    });

    test('kind unknown and an unrecognized category are fallbacks', () {
      final r = report([
        res('textile', 'unknown', confidence: 0.9),
        res('textile', 'made_up_category', confidence: 0.99),
      ]);
      expect(r.fallbackRate, 1.0);
      expect(r.accuracyWhenActed, isNull);
      expect(r.top1Accuracy, 0.0);
    });

    test('a request failure counts as wrong and as a fallback', () {
      final r = report([
        res('textile', 'textile'),
        res('textile', null, error: 'timeout', ms: 8000),
      ]);
      expect(r.top1Accuracy, 0.5);
      expect(r.fallbackRate, 0.5);
      expect(r.accuracyWhenActed, 1.0);
      expect(r.wrong.single.predictedLabel, 'request failed (timeout)');
    });

    test('empty input gives null metrics and no crash', () {
      final r = report([]);
      expect(r.total, 0);
      expect(r.top1Accuracy, isNull);
      expect(r.accuracyWhenActed, isNull);
      expect(r.fallbackRate, isNull);
      expect(r.meanLatency, isNull);
      expect(r.p95Latency, isNull);
      expect(r.wrong, isEmpty);
      final md = renderMarkdown(
        r,
        generatedAt: DateTime.utc(2026, 11, 20),
        endpointHost: 'x.supabase.co',
      );
      expect(md, contains('n/a'));
      expect(md, contains('None.'));
    });

    test('p95 is nearest-rank and the mean is exact', () {
      final r = report([
        for (var i = 1; i <= 20; i++) res('textile', 'textile', ms: i * 100),
      ]);
      // ceil(0.95 * 20) = 19th value of 100..2000 ms.
      expect(r.p95Latency, const Duration(milliseconds: 1900));
      expect(r.meanLatency, const Duration(milliseconds: 1050));
      expect(report([res('textile', 'textile', ms: 500)]).p95Latency,
          const Duration(milliseconds: 500));
    });

    test('perCategory counts photos and correct answers by label', () {
      final r = report([
        res('textile', 'textile'),
        res('textile', 'sharps'),
        res('sharps', 'sharps'),
      ]);
      expect(r.perCategory['textile'], (n: 2, correct: 1));
      expect(r.perCategory['sharps'], (n: 1, correct: 1));
    });
  });

  group('renderMarkdown', () {
    final md = renderMarkdown(
      report([
        res('textile', 'textile', ms: 1000, file: 'shirt.jpg'),
        res('sharps', 'textile', confidence: 0.82, file: 'a|b.jpg'),
        res('textile', null, error: 'timeout', ms: 8000, file: 'old.jpg'),
      ]),
      generatedAt: DateTime.utc(2026, 11, 20, 9, 30),
      endpointHost: 'abc.supabase.co',
      model: 'claude-haiku-5-5',
    );

    test('has the headline metrics', () {
      expect(md, startsWith('# Eval results'));
      expect(md, contains('abc.supabase.co'));
      expect(md, contains('2026-11-20T09:30:00.000Z'));
      expect(md, contains('Model: claude-haiku-5-5.'));
      expect(md, contains('| Photos | 3 |'));
      expect(md, contains('| Top-1 category accuracy | 33.3% (1/3) |'));
      expect(md, contains('| Accuracy at confidence >= 0.6 | 50.0% (1/2) |'));
      expect(md, contains('| Fallback rate (sent to the picker) | 33.3% (1/3) |'));
      expect(md, contains('| Mean latency | 3.33 s |'));
      expect(md, contains('| p95 latency | 8.00 s |'));
    });

    test('lists wrong answers with label, predicted and confidence', () {
      expect(md, contains(r'| a\|b.jpg | sharps | textile | 0.82 |'));
      expect(md,
          contains('| old.jpg | textile | request failed (timeout) | n/a |'));
      expect(md, isNot(contains('shirt.jpg')));
    });

    test('has a per-category table', () {
      expect(md, contains('| sharps | 1 | 0 |'));
      expect(md, contains('| textile | 2 | 1 |'));
    });
  });

  group('parseLabels', () {
    test('accepts known ids', () {
      expect(
        parseLabels('{"a.jpg":"textile","b.jpg":"sharps"}', _ids),
        {'a.jpg': 'textile', 'b.jpg': 'sharps'},
      );
    });

    test('rejects an id that is not in the rules, naming every offender', () {
      expect(
        () => parseLabels('{"a.jpg":"nope","b.jpg":"also_nope"}', _ids),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('a.jpg'), contains('b.jpg'), contains('nope')),
          ),
        ),
      );
    });

    test('rejects non-object and non-string entries and bad JSON', () {
      expect(() => parseLabels('[1]', _ids), throwsFormatException);
      expect(() => parseLabels('{"a.jpg": 3}', _ids), throwsFormatException);
      expect(() => parseLabels('{oops', _ids), throwsFormatException);
    });
  });

  group('labels.example.json', () {
    test('only uses category ids that exist in the shipped rules', () {
      final ids = ruleIds(File('assets/disposal_rules.json').readAsStringSync());
      final labels = parseLabels(
        File('tool/eval/labels.example.json').readAsStringSync(),
        ids,
      );
      expect(labels, isNotEmpty);
    });
  });

  group('ruleIds', () {
    test('reads ids from the rules JSON', () {
      expect(
        ruleIds('{"method":"m","rules":[{"id":"a"},{"id":"b"}]}'),
        {'a', 'b'},
      );
    });
  });

  group('evaluatePhoto', () {
    const key = 'secret-anon-key';
    final endpoint = Uri.parse('https://x.supabase.co/functions/v1/identify');

    Future<EvalResult> run(MockClient c, Uint8List bytes) => evaluatePhoto(
      client: c,
      endpoint: endpoint,
      anonKey: key,
      file: 'p.jpg',
      label: 'textile',
      photoBytes: bytes,
      timeout: const Duration(milliseconds: 200),
    );

    test('posts exactly what the app posts: headers, body, no GPS', () async {
      late http.Request seen;
      final c = MockClient((req) async {
        seen = req;
        return http.Response(
          jsonEncode({
            'item_name': 'Shirt',
            'kind': 'object',
            'category_id': 'textile',
            'confidence': 0.93,
            'condition': 'good',
            'days_left': null,
            'reusable': true,
          }),
          200,
        );
      });
      final r = await run(c, jpegWithGps(2000, 1000));

      expect(r.error, isNull);
      expect(r.categoryId, 'textile');
      expect(r.confidence, 0.93);
      expect(seen.url, endpoint);
      expect(seen.headers['Authorization'], 'Bearer $key');
      expect(seen.headers['apikey'], key);
      expect(seen.headers['Content-Type'], startsWith('application/json'));
      final sent = jsonDecode(seen.body) as Map<String, dynamic>;
      expect(sent.keys.toSet(), {'image_base64', 'mime'});
      expect(sent['mime'], 'image/jpeg');
      final bytes = base64Decode(sent['image_base64'] as String);
      expect(img.decodeJpg(bytes)!.width, kMaxImageEdge);
      expect(hasExifSegment(Uint8List.fromList(bytes)), isFalse);
    });

    test('non-200, malformed body, timeout and network error are failures',
        () async {
      final photo = jpegWithGps(100, 100);
      expect(
        (await run(MockClient((_) async => http.Response('x', 500)), photo))
            .error,
        'HTTP 500',
      );
      expect(
        (await run(MockClient((_) async => http.Response('{no', 200)), photo))
            .error,
        'malformed response',
      );
      expect(
        (await run(MockClient((_) async => http.Response('[]', 200)), photo))
            .error,
        'malformed response',
      );
      expect(
        (await run(
          MockClient((_) => Completer<http.Response>().future),
          photo,
        ))
            .error,
        'timeout',
      );
      final thrown = await run(
        MockClient((_) async => throw http.ClientException('boom $key')),
        photo,
      );
      expect(thrown.failed, isTrue);
      expect(thrown.error, isNot(contains(key)));
    });

    test('an undecodable photo is a failure without a request', () async {
      var called = false;
      final c = MockClient((_) async {
        called = true;
        return http.Response('{}', 200);
      });
      final r = await run(c, Uint8List.fromList([1, 2, 3]));
      expect(r.error, 'undecodable photo');
      expect(called, isFalse);
    });
  });
}
