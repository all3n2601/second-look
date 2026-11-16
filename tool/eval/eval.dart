// Eval harness: sends labeled photos through the real `identify` endpoint
// exactly as the app does (same downscale, headers and body) and reports
// accuracy, fallback rate and latency.
//
//   SUPABASE_ANON_KEY=... dart run tool/eval/eval.dart \
//     --endpoint https://<ref>.supabase.co/functions/v1/identify \
//     --photos tool/eval/photos --labels tool/eval/labels.json \
//     [--out docs/eval-results.md]
//
// The anon key is read from the environment only; it is never written to disk
// or printed. See tool/eval/README.md.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:second_look/data/image_prep.dart';

import 'eval_report.dart';

/// Same per-request timeout as the app's `ScanApi` default, so a photo the app
/// would give up on counts as a failed request here too.
const Duration kDefaultTimeout = Duration(seconds: 8);

/// Ids of every rule in the rules JSON (`assets/disposal_rules.json`).
Set<String> ruleIds(String rulesJson) {
  final decoded = jsonDecode(rulesJson) as Map<String, dynamic>;
  return {
    for (final r in decoded['rules'] as List)
      (r as Map<String, dynamic>)['id'] as String,
  };
}

/// Posts one photo like `ScanApi.identify` does and records the outcome.
/// Never throws and never includes [anonKey] in the result: any error text is
/// scrubbed of it.
Future<EvalResult> evaluatePhoto({
  required http.Client client,
  required Uri endpoint,
  required String anonKey,
  required String file,
  required String label,
  required List<int> photoBytes,
  Duration timeout = kDefaultTimeout,
}) async {
  EvalResult failure(String why, Duration latency) => EvalResult(
        file: file,
        label: label,
        latency: latency,
        error: why.replaceAll(anonKey, '***'),
      );

  final List<int> small;
  try {
    small = downscaleJpeg(Uint8List.fromList(photoBytes));
  } catch (_) {
    return failure('undecodable photo', Duration.zero);
  }

  final clock = Stopwatch()..start();
  final http.Response response;
  try {
    response = await client
        .post(
          endpoint,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $anonKey',
            'apikey': anonKey,
          },
          body: jsonEncode({
            'image_base64': base64Encode(small),
            'mime': 'image/jpeg',
          }),
        )
        .timeout(timeout);
  } on TimeoutException {
    return failure('timeout', clock.elapsed);
  } catch (e) {
    return failure('${e.runtimeType}', clock.elapsed);
  }
  clock.stop();

  if (response.statusCode != 200) {
    return failure('HTTP ${response.statusCode}', clock.elapsed);
  }
  try {
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body is! Map<String, dynamic>) throw const FormatException();
    final confidence = body['confidence'];
    return EvalResult(
      file: file,
      label: label,
      latency: clock.elapsed,
      kind: body['kind'] as String,
      categoryId: body['category_id'] as String,
      itemName: body['item_name'] as String?,
      confidence: (confidence as num).toDouble(),
    );
  } catch (_) {
    return failure('malformed response', clock.elapsed);
  }
}

const _usage = '''
Usage: dart run tool/eval/eval.dart --endpoint <url> --photos <dir> --labels <labels.json> [options]

  --endpoint <url>    identify function URL (required)
  --photos <dir>      folder with the labeled photos (required)
  --labels <file>     labels.json: { "file.jpg": "category_id" } (required)
  --out <file>        also write the markdown report here (e.g. docs/eval-results.md)
  --rules <file>      rules JSON (default assets/disposal_rules.json)
  --timeout <secs>    per-request timeout (default 8, like the app)

The anon key is read from the SUPABASE_ANON_KEY environment variable.''';

void main(List<String> args) async {
  exitCode = await run(args);
}

/// The whole CLI; returns the process exit code.
Future<int> run(List<String> args) async {
  final opts = <String, String>{};
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a == '--help' || a == '-h') {
      stdout.writeln(_usage);
      return 0;
    }
    if (!a.startsWith('--') || i + 1 >= args.length) {
      stderr.writeln('Bad argument: $a\n\n$_usage');
      return 64;
    }
    opts[a.substring(2)] = args[++i];
  }
  for (final required in ['endpoint', 'photos', 'labels']) {
    if (!opts.containsKey(required)) {
      stderr.writeln('Missing --$required\n\n$_usage');
      return 64;
    }
  }
  final anonKey = Platform.environment['SUPABASE_ANON_KEY'] ?? '';
  if (anonKey.isEmpty) {
    stderr.writeln('Set the SUPABASE_ANON_KEY environment variable '
        '(the project anon key; it is never written anywhere).');
    return 64;
  }
  final endpoint = Uri.tryParse(opts['endpoint']!);
  if (endpoint == null || !endpoint.hasScheme || endpoint.host.isEmpty) {
    stderr.writeln('--endpoint is not a valid URL');
    return 64;
  }
  final timeoutSecs = int.tryParse(opts['timeout'] ?? '');
  final timeout =
      timeoutSecs == null ? kDefaultTimeout : Duration(seconds: timeoutSecs);

  final rulesFile = File(opts['rules'] ?? 'assets/disposal_rules.json');
  final labelsFile = File(opts['labels']!);
  final photosDir = Directory(opts['photos']!);
  for (final f in [rulesFile, labelsFile]) {
    if (!f.existsSync()) {
      stderr.writeln('File not found: ${f.path}');
      return 66;
    }
  }
  if (!photosDir.existsSync()) {
    stderr.writeln('Photos folder not found: ${photosDir.path}');
    return 66;
  }

  final validIds = ruleIds(rulesFile.readAsStringSync());
  final Map<String, String> labels;
  try {
    labels = parseLabels(labelsFile.readAsStringSync(), validIds);
  } on FormatException catch (e) {
    stderr.writeln('Bad labels file:\n${e.message}');
    return 65;
  }
  if (labels.isEmpty) {
    stderr.writeln('labels file has no entries');
    return 65;
  }
  final missing = [
    for (final name in labels.keys)
      if (!File('${photosDir.path}/$name').existsSync()) name,
  ];
  if (missing.isNotEmpty) {
    stderr.writeln('Labeled photos not found in ${photosDir.path}:\n'
        '${missing.join('\n')}');
    return 66;
  }

  final client = http.Client();
  final results = <EvalResult>[];
  var i = 0;
  for (final entry in labels.entries) {
    i++;
    final bytes = File('${photosDir.path}/${entry.key}').readAsBytesSync();
    final r = await evaluatePhoto(
      client: client,
      endpoint: endpoint,
      anonKey: anonKey,
      file: entry.key,
      label: entry.value,
      photoBytes: bytes,
      timeout: timeout,
    );
    results.add(r);
    stdout.writeln('[$i/${labels.length}] ${entry.key}: '
        'label ${entry.value}, got ${r.predictedLabel}'
        '${r.confidence == null ? '' : ' (${r.confidence!.toStringAsFixed(2)})'}'
        ' in ${formatLatency(r.latency)}');
  }
  client.close();

  final report = EvalReport(results, validIds: validIds);
  final markdown = renderMarkdown(
    report,
    generatedAt: DateTime.now(),
    endpointHost: endpoint.host,
  );
  stdout
    ..writeln()
    ..write(markdown);
  final out = opts['out'];
  if (out != null) {
    File(out)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(markdown);
    stdout.writeln('\nWrote $out');
  }
  return 0;
}
