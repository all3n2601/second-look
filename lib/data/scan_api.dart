import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/decision_engine.dart' show kMinConfidence;
import '../core/disposal_rules.dart';
import '../core/models.dart';
import 'image_prep.dart';
import 'scan_cache.dart';

export 'image_prep.dart' show downscaleJpeg;

enum ScanFailure { offline, timeout, unrecognized }

/// Either a usable [result] (known category, confidence at or above
/// [kMinConfidence]) or a [failure], never both.
class ScanOutcome {
  const ScanOutcome.success(ScanResult this.result) : failure = null;
  const ScanOutcome.failed(ScanFailure this.failure) : result = null;

  final ScanResult? result;
  final ScanFailure? failure;
}

/// A short household recipe suggested for a food item.
class Recipe {
  const Recipe({required this.title, required this.steps});

  final String title;
  final List<String> steps;
}

/// Most recipes the app shows (the server also caps at 3).
const int kMaxRecipes = 3;

/// Longest item name the `recipes` function accepts.
const int kMaxRecipeItemName = 80;

/// The `recipes` function lives next to `identify`: swaps the last path segment
/// `identify` for `recipes` (a sibling `recipes` path for any other endpoint).
Uri deriveRecipesEndpoint(Uri identify) {
  // Edit the path string (not pathSegments) so a relative or absolute path
  // keeps its leading slash.
  final trimmed = identify.path.replaceFirst(RegExp(r'/+$'), '');
  final cut = trimmed.lastIndexOf('/');
  final parent = cut < 0 ? '' : trimmed.substring(0, cut + 1);
  return identify.replace(path: '${parent}recipes');
}

/// sha256 hex digest, used as the cache key.
String hashBytes(Uint8List bytes) => sha256.convert(bytes).toString();

/// Production downscaler: same work as [downscaleJpeg], off the UI isolate.
Future<Uint8List> downscaleOffUiIsolate(Uint8List bytes) =>
    compute(downscaleJpeg, bytes);

class ScanApi {
  /// [downscaler] defaults to running [downscaleJpeg] on a background
  /// isolate; tests inject a synchronous one.
  ScanApi({
    required this._client,
    required this._endpoint,
    Uri? recipesEndpoint,
    required this._anonKey,
    required this._rules,
    required this._cache,
    this._timeout = const Duration(seconds: 8),
    Future<Uint8List> Function(Uint8List bytes)? downscaler,
    bool Function()? identifyEnabled,
  }) : _identifyEnabled = identifyEnabled ?? _always,
       _downscaler = downscaler ?? downscaleOffUiIsolate,
       recipesEndpoint = recipesEndpoint ?? deriveRecipesEndpoint(_endpoint);

  final http.Client _client;
  final Uri _endpoint;

  /// Where [recipes] posts. Defaults to the `recipes` sibling of the identify
  /// endpoint.
  final Uri recipesEndpoint;
  final String _anonKey;
  final RuleBook _rules;
  final ScanCache _cache;
  final Duration _timeout;
  final Future<Uint8List> Function(Uint8List bytes) _downscaler;

  /// Settings > "Identify with AI". Evaluated per call. While false nothing is
  /// ever sent: [identify] returns [ScanFailure.unrecognized] (the manual
  /// picker) and [recipes] returns `[]`, without touching the network.
  final bool Function() _identifyEnabled;

  static bool _always() => true;

  static const _unrecognized = ScanOutcome.failed(ScanFailure.unrecognized);

  Future<ScanOutcome> identify(Uint8List jpegBytes) async {
    if (!_identifyEnabled()) return _unrecognized;
    final Uint8List small;
    try {
      small = await _downscaler(jpegBytes);
    } catch (_) {
      return _unrecognized;
    }
    final hash = hashBytes(small);

    // A cache problem must never block a scan.
    try {
      final cached = await _cache.get(hash);
      if (cached != null) return ScanOutcome.success(cached);
    } catch (_) {}

    final http.Response response;
    try {
      response = await _client
          .post(
            _endpoint,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $_anonKey',
              'apikey': _anonKey,
            },
            body: jsonEncode({
              'image_base64': base64Encode(small),
              'mime': 'image/jpeg',
            }),
          )
          .timeout(_timeout);
    } on TimeoutException {
      return const ScanOutcome.failed(ScanFailure.timeout);
    } on SocketException {
      return const ScanOutcome.failed(ScanFailure.offline);
    } on http.ClientException {
      return const ScanOutcome.failed(ScanFailure.offline);
    } catch (_) {
      // Anything else (e.g. ArgumentError from a malformed endpoint) means the
      // service could not be reached; identify must never throw.
      return const ScanOutcome.failed(ScanFailure.offline);
    }

    if (response.statusCode != 200) {
      // The scanner itself is unavailable (auth rejected, rate limited, or a
      // server error), which is not the same as "we can't tell what that is".
      // 400/413 and other client errors mean the photo was the problem.
      final status = response.statusCode;
      final unavailable =
          status == 401 || status == 403 || status == 429 || status >= 500;
      return unavailable
          ? const ScanOutcome.failed(ScanFailure.offline)
          : _unrecognized;
    }

    final ScanResult parsed;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) return _unrecognized;
      parsed = ScanResult.fromJson(decoded);
    } catch (_) {
      return _unrecognized;
    }

    final rule = _rules.byId(parsed.categoryId);
    if (parsed.kind == ItemKind.unknown ||
        parsed.confidence < kMinConfidence ||
        rule == null) {
      return _unrecognized;
    }

    // The model may return a valid category with an empty item name: show and
    // list the category's own name instead of a blank tag.
    final result = parsed.itemName.trim().isEmpty
        ? ScanResult(
            itemName: rule.name,
            kind: parsed.kind,
            categoryId: parsed.categoryId,
            confidence: parsed.confidence,
            condition: parsed.condition,
            daysLeft: parsed.daysLeft,
            reusable: parsed.reusable,
          )
        : parsed;

    try {
      await _cache.put(hash, result);
    } catch (_) {}
    return ScanOutcome.success(result);
  }

  /// Recipes already fetched this session, by (item name, days left). Failures
  /// are removed so the next call retries; an in-flight request is shared.
  final Map<String, Future<List<Recipe>>> _recipeCache = {};

  /// Up to [kMaxRecipes] short recipes for [itemName]. Never throws: any
  /// failure (offline, timeout, bad status, malformed body) gives `[]`.
  Future<List<Recipe>> recipes(String itemName, int? daysLeft) {
    if (!_identifyEnabled()) return Future.value(const []);
    final name = String.fromCharCodes(
      itemName.trim().runes.take(kMaxRecipeItemName),
    );
    if (name.isEmpty) return Future.value(const []);
    final key = '$daysLeft|$name';
    final pending = _recipeCache[key];
    if (pending != null) return pending;
    final request = _fetchRecipes(name, daysLeft).then((list) {
      if (list.isEmpty) _recipeCache.remove(key);
      return list;
    });
    _recipeCache[key] = request;
    return request;
  }

  Future<List<Recipe>> _fetchRecipes(String name, int? daysLeft) async {
    try {
      final response = await _client
          .post(
            recipesEndpoint,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $_anonKey',
              'apikey': _anonKey,
            },
            body: jsonEncode({'item_name': name, 'days_left': daysLeft}),
          )
          .timeout(_timeout);
      if (response.statusCode != 200) return const [];
      return _parseRecipes(jsonDecode(utf8.decode(response.bodyBytes)));
    } catch (_) {
      // Timeouts, socket errors, ArgumentError from a malformed endpoint and
      // bad JSON all mean "no recipes"; the screen shows a plain tip instead.
      return const [];
    }
  }
}

List<Recipe> _parseRecipes(Object? decoded) {
  if (decoded is! Map) return const [];
  final list = decoded['recipes'];
  if (list is! List) return const [];
  final out = <Recipe>[];
  for (final item in list) {
    if (item is! Map) continue;
    final title = item['title'];
    final rawSteps = item['steps'];
    if (title is! String || title.trim().isEmpty || rawSteps is! List) continue;
    final steps = [
      for (final s in rawSteps)
        if (s is String && s.trim().isNotEmpty) s.trim(),
    ];
    if (steps.isEmpty) continue;
    out.add(Recipe(title: title.trim(), steps: steps));
    if (out.length == kMaxRecipes) break;
  }
  return out;
}
