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
import 'dart:io' as io show stdout, stderr;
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
  EvalResult failure(String why, Duration? latency) => EvalResult(
        file: file,
        label: label,
        latency: latency,
        error: why.replaceAll(anonKey, '***'),
      );

  final List<int> small;
  try {
    small = downscaleJpeg(Uint8List.fromList(photoBytes));
  } catch (_) {
    // No request is sent, so there is no latency to report.
    return failure('undecodable photo', null);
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

const _photoExtensions = {'.jpg', '.jpeg', '.png', '.heic', '.webp'};

/// Photo files in [dir] (by extension, case-insensitive) that have no entry in
/// [labeled]; sorted. They are not evaluated, so the run lists them.
List<String> unlabeledPhotos(Directory dir, Set<String> labeled) {
  final names = <String>[];
  for (final e in dir.listSync(followLinks: false)) {
    if (e is! File) continue;
    final name = e.uri.pathSegments.last;
    final dot = name.lastIndexOf('.');
    if (dot < 0) continue;
    if (!_photoExtensions.contains(name.substring(dot).toLowerCase())) continue;
    if (!labeled.contains(name)) names.add(name);
  }
  return names..sort();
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
Future<int> run(
  List<String> args, {
  Map<String, String>? environment,
  http.Client? client,
  StringSink? out,
  StringSink? err,
}) async {
  final stdout = out ?? io.stdout;
  final stderr = err ?? io.stderr;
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
  final anonKey = (environment ?? Platform.environment)['SUPABASE_ANON_KEY'] ?? '';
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
  var timeout = kDefaultTimeout;
  if (opts.containsKey('timeout')) {
    final secs = int.tryParse(opts['timeout']!.trim());
    if (secs == null || secs <= 0) {
      stderr.writeln('--timeout must be a whole number of seconds greater '
          'than 0 (got "${opts['timeout']}")');
      return 64;
    }
    timeout = Duration(seconds: secs);
  }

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

  final unlabeled = unlabeledPhotos(photosDir, labels.keys.toSet());
  if (unlabeled.isNotEmpty) {
    stdout.writeln('Note: ${unlabeled.length} '
        '${unlabeled.length == 1 ? 'photo has' : 'photos have'} no label in '
        '${labelsFile.path} and ${unlabeled.length == 1 ? 'was' : 'were'} '
        'skipped:\n  ${unlabeled.join('\n  ')}\n');
  }

  final httpClient = client ?? http.Client();
  final results = <EvalResult>[];
  var i = 0;
  for (final entry in labels.entries) {
    i++;
    EvalResult r;
    try {
      final bytes = File('${photosDir.path}/${entry.key}').readAsBytesSync();
      r = await evaluatePhoto(
        client: httpClient,
        endpoint: endpoint,
        anonKey: anonKey,
        file: entry.key,
        label: entry.value,
        photoBytes: bytes,
        timeout: timeout,
      );
    } on FileSystemException {
      // One bad file must not abort a 60-photo run: record it and go on.
      r = EvalResult(
        file: entry.key,
        label: entry.value,
        error: 'unreadable photo',
      );
    }
    results.add(r);
    stdout.writeln('[$i/${labels.length}] ${entry.key}: '
        'label ${entry.value}, got ${r.predictedLabel}'
        '${r.confidence == null ? '' : ' (${r.confidence!.toStringAsFixed(2)})'}'
        ' in ${formatLatency(r.latency)}');
  }
  if (client == null) httpClient.close();

  final report = EvalReport(results, validIds: validIds);
  final markdown = renderMarkdown(
    report,
    generatedAt: DateTime.now(),
    endpointHost: endpoint.host,
  );
  stdout
    ..writeln()
    ..write(markdown);
  final outPath = opts['out'];
  if (outPath != null) {
    File(outPath)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(markdown);
    stdout.writeln('\nWrote $outPath');
  }
  return 0;
}
