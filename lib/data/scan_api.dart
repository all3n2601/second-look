import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import '../core/decision_engine.dart' show kMinConfidence;
import '../core/disposal_rules.dart';
import '../core/models.dart';
import 'scan_cache.dart';

enum ScanFailure { offline, timeout, unrecognized }

/// Either a usable [result] (known category, confidence at or above
/// [kMinConfidence]) or a [failure], never both.
class ScanOutcome {
  const ScanOutcome.success(ScanResult this.result) : failure = null;
  const ScanOutcome.failed(ScanFailure this.failure) : result = null;

  final ScanResult? result;
  final ScanFailure? failure;
}

/// Longest image edge sent to the server.
const int kMaxImageEdge = 1024;
const int kJpegQuality = 80;

/// Decodes, applies EXIF orientation, shrinks so the longest edge is at most
/// [kMaxImageEdge] (never upscales) and re-encodes as JPEG at [kJpegQuality].
/// Throws [FormatException] when [bytes] is not a decodable image.
Uint8List downscaleJpeg(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('Not a decodable image');
  }
  var image = img.bakeOrientation(decoded);
  if (max(image.width, image.height) > kMaxImageEdge) {
    image = image.width >= image.height
        ? img.copyResize(image, width: kMaxImageEdge)
        : img.copyResize(image, height: kMaxImageEdge);
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: kJpegQuality));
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
    required this._anonKey,
    required this._rules,
    required this._cache,
    this._timeout = const Duration(seconds: 8),
    Future<Uint8List> Function(Uint8List bytes)? downscaler,
  }) : _downscaler = downscaler ?? downscaleOffUiIsolate;

  final http.Client _client;
  final Uri _endpoint;
  final String _anonKey;
  final RuleBook _rules;
  final ScanCache _cache;
  final Duration _timeout;
  final Future<Uint8List> Function(Uint8List bytes) _downscaler;

  static const _unrecognized = ScanOutcome.failed(ScanFailure.unrecognized);

  Future<ScanOutcome> identify(Uint8List jpegBytes) async {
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

    if (response.statusCode != 200) return _unrecognized;

    final ScanResult result;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) return _unrecognized;
      result = ScanResult.fromJson(decoded);
    } catch (_) {
      return _unrecognized;
    }

    if (result.kind == ItemKind.unknown ||
        result.confidence < kMinConfidence ||
        _rules.byId(result.categoryId) == null) {
      return _unrecognized;
    }

    try {
      await _cache.put(hash, result);
    } catch (_) {}
    return ScanOutcome.success(result);
  }
}
