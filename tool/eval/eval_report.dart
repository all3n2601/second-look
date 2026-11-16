// Pure computation and markdown output for the eval harness. No Flutter, no
// network and no file access here, so it is fully unit-testable
// (test/tool/eval_test.dart).
import 'dart:convert';

/// The app only acts on a scan at or above this confidence; below it the user
/// gets the manual picker. Mirrors `kMinConfidence` in
/// lib/core/decision_engine.dart (a test keeps the two equal; that file
/// imports Flutter, so it cannot be imported here).
const double kActConfidence = 0.6;

/// What one photo produced.
class EvalResult {
  const EvalResult({
    required this.file,
    required this.label,
    this.latency,
    this.kind,
    this.categoryId,
    this.itemName,
    this.confidence,
    this.error,
  });

  final String file;

  /// Ground-truth category id from labels.json.
  final String label;

  /// Wall-clock time of the identify request (not image prep). Null when no
  /// request was sent (the photo could not be read or decoded); such photos
  /// are left out of the mean and p95.
  final Duration? latency;

  /// Fields of the identify response; all null when the request failed.
  final String? kind;
  final String? categoryId;
  final String? itemName;
  final double? confidence;

  /// Set when there is no usable response: timeout, network error, non-200
  /// status, malformed body or an undecodable photo.
  final String? error;

  bool get failed => error != null;

  /// What the model answered for display: the category id, `unknown`, or the
  /// failure.
  String get predictedLabel =>
      failed ? 'request failed ($error)' : (categoryId ?? 'unknown');
}

/// Metrics over a run. Mirrors how `ScanApi.identify` decides whether the app
/// acts on a scan: a failed request, kind `unknown`, confidence below
/// [threshold] or a category id missing from the rules all send the user to
/// the picker (a "fallback").
class EvalReport {
  EvalReport(
    Iterable<EvalResult> results, {
    required this._validIds,
    this.threshold = kActConfidence,
  }) : results = List.unmodifiable(results);

  final List<EvalResult> results;
  final Set<String> _validIds;
  final double threshold;

  int get total => results.length;

  /// True when the app would go to the picker instead of acting.
  bool isFallback(EvalResult r) {
    if (r.failed) return true;
    if (r.kind == null || r.kind == 'unknown') return true;
    final id = r.categoryId;
    if (id == null || !_validIds.contains(id)) return true;
    final c = r.confidence;
    return c == null || c < threshold;
  }

  /// A failed request never counts as correct.
  bool isCorrect(EvalResult r) => !r.failed && r.categoryId == r.label;

  int get correct => results.where(isCorrect).length;
  int get fallbackCount => results.where(isFallback).length;
  int get actedCount => total - fallbackCount;
  int get actedCorrect =>
      results.where((r) => !isFallback(r) && isCorrect(r)).length;

  /// Top-1 category accuracy over every photo; null for an empty run.
  double? get top1Accuracy => total == 0 ? null : correct / total;

  /// Accuracy among results the app would act on (confidence at or above
  /// [threshold], known category); null when none qualify.
  double? get accuracyWhenActed =>
      actedCount == 0 ? null : actedCorrect / actedCount;

  /// Share of photos that would go to the manual picker; null when empty.
  double? get fallbackRate => total == 0 ? null : fallbackCount / total;

  /// Latencies of the photos that actually sent a request, sorted.
  List<Duration> get _sortedLatencies => [
        for (final r in results)
          if (r.latency != null) r.latency!,
      ]..sort();

  /// Mean request latency over photos that sent a request (failed requests
  /// included, unreadable and undecodable photos not).
  Duration? get meanLatency {
    final all = _sortedLatencies;
    if (all.isEmpty) return null;
    final us = all.fold<int>(0, (a, d) => a + d.inMicroseconds);
    return Duration(microseconds: (us / all.length).round());
  }

  /// 95th percentile latency by nearest rank, same population as the mean.
  Duration? get p95Latency {
    final sorted = _sortedLatencies;
    if (sorted.isEmpty) return null;
    final rank = (0.95 * sorted.length).ceil().clamp(1, sorted.length);
    return sorted[rank - 1];
  }

  /// Photos whose answer differs from the label, including failed requests.
  List<EvalResult> get wrong => results.where((r) => !isCorrect(r)).toList();

  /// Per label: (photos, correct), sorted by label.
  Map<String, ({int n, int correct})> get perCategory {
    final out = <String, ({int n, int correct})>{};
    for (final r in results) {
      final cur = out[r.label] ?? (n: 0, correct: 0);
      out[r.label] = (n: cur.n + 1, correct: cur.correct + (isCorrect(r) ? 1 : 0));
    }
    return Map.fromEntries(
      out.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
  }
}

String formatPercent(double? v) =>
    v == null ? 'n/a' : '${(v * 100).toStringAsFixed(1)}%';

String formatLatency(Duration? d) =>
    d == null ? 'n/a' : '${(d.inMilliseconds / 1000).toStringAsFixed(2)} s';

String _cell(String s) => s.replaceAll('|', r'\|').replaceAll('\n', ' ');

/// Markdown for docs/eval-results.md. [generatedAt] and [endpointHost] are
/// parameters so the output is deterministic in tests. The endpoint host is
/// the only connection detail written; the anon key never reaches this
/// function.
String renderMarkdown(
  EvalReport r, {
  required DateTime generatedAt,
  required String endpointHost,
  String? model,
}) {
  final b = StringBuffer()
    ..writeln('# Eval results')
    ..writeln()
    ..writeln('Measured by `tool/eval/eval.dart` against the `identify` '
        'function at `$endpointHost`.')
    ..writeln('Generated ${generatedAt.toUtc().toIso8601String()}.');
  if (model != null) b.writeln('Model: $model.');
  b
    ..writeln()
    ..writeln('| Metric | Value |')
    ..writeln('| --- | --- |')
    ..writeln('| Photos | ${r.total} |')
    ..writeln('| Top-1 category accuracy | ${formatPercent(r.top1Accuracy)} '
        '(${r.correct}/${r.total}) |')
    ..writeln('| Accuracy at confidence >= ${r.threshold} '
        '| ${formatPercent(r.accuracyWhenActed)} '
        '(${r.actedCorrect}/${r.actedCount}) |')
    ..writeln('| Fallback rate (sent to the picker) '
        '| ${formatPercent(r.fallbackRate)} '
        '(${r.fallbackCount}/${r.total}) |')
    ..writeln('| Mean latency | ${formatLatency(r.meanLatency)} |')
    ..writeln('| p95 latency | ${formatLatency(r.p95Latency)} |')
    ..writeln()
    ..writeln('Fallback means the app would open the manual picker: the '
        'request failed, the model answered `unknown`, its confidence was '
        'below ${r.threshold}, or it named a category the app does not have. '
        'A failed request counts as wrong and as a fallback. Latency is the '
        'identify request only (image prep excluded) and includes failed '
        'requests; photos that could not be read or decoded sent no request '
        'and are left out of it.')
    ..writeln()
    ..writeln('## Wrong answers')
    ..writeln();
  final wrong = r.wrong;
  if (wrong.isEmpty) {
    b.writeln('None.');
  } else {
    b
      ..writeln('| Photo | Label | Predicted | Confidence |')
      ..writeln('| --- | --- | --- | --- |');
    for (final w in wrong) {
      final c = w.confidence;
      b.writeln('| ${_cell(w.file)} | ${_cell(w.label)} '
          '| ${_cell(w.predictedLabel)} '
          '| ${c == null ? 'n/a' : c.toStringAsFixed(2)} |');
    }
  }
  b
    ..writeln()
    ..writeln('## Per category')
    ..writeln();
  final per = r.perCategory;
  if (per.isEmpty) {
    b.writeln('No photos.');
  } else {
    b
      ..writeln('| Category | Photos | Correct |')
      ..writeln('| --- | --- | --- |');
    per.forEach((id, v) => b.writeln('| ${_cell(id)} | ${v.n} | ${v.correct} |'));
  }
  return b.toString();
}

/// Parses labels.json (`{ "file.jpg": "category_id" }`) and checks every
/// category id against [validIds]. Throws [FormatException] naming every
/// problem, so one run lists them all.
Map<String, String> parseLabels(String json, Set<String> validIds) {
  final Object? decoded;
  try {
    decoded = jsonDecode(json);
  } on FormatException catch (e) {
    throw FormatException('labels file is not valid JSON: ${e.message}');
  }
  if (decoded is! Map) {
    throw const FormatException(
      'labels file must be a JSON object: { "file.jpg": "category_id" }',
    );
  }
  final out = <String, String>{};
  final problems = <String>[];
  decoded.forEach((k, v) {
    if (k is! String || v is! String) {
      problems.add('entry $k: both file name and category id must be strings');
    } else if (!validIds.contains(v)) {
      problems.add('$k: "$v" is not a category in the rules JSON');
    } else {
      out[k] = v;
    }
  });
  if (problems.isNotEmpty) {
    throw FormatException(problems.join('\n'));
  }
  return out;
}
