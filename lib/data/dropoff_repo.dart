import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../core/disposal_rules.dart';
import '../core/models.dart';

/// Key used with [DropOffRepo.nearest] to search for food pantries instead of
/// a disposal rule.
const String kPantryKey = 'food_pantry';

/// Overpass filter for food pantries / food banks.
const String kPantryOsmFilter =
    '["amenity"="social_facility"]["social_facility"="food_bank"]';

const String kOverpassUrl = 'https://overpass-api.de/api/interpreter';
const String kDropoffSeedAsset = 'assets/seed/dropoffs_boston.json';
const String kPantrySeedAsset = 'assets/seed/pantries_boston.json';

const int kSearchRadiusMeters = 5000;

/// Seed entries farther than this from the user are ignored, so someone far
/// from Boston gets `[]` (and the generic card) instead of a distant list.
const double kSeedMaxDistanceMeters = 50000;
const Duration kOverpassTimeout = Duration(seconds: 4);
const String _userAgent =
    'SecondLook/1.0 (disposal drop-off finder; Flutter; hackathon app)';

/// Builds an Overpass QL query for nodes, ways and relations matching
/// [osmFilter] within [radiusMeters] of the point. `out center;` makes ways
/// and relations carry a `center` coordinate. The point is rounded to 3
/// decimals (about 100 m) because the query goes to the public Overpass API;
/// distances are still computed locally from the exact point.
String buildOverpassQuery(
  String osmFilter,
  double lat,
  double lng,
  int radiusMeters,
) {
  final around =
      '(around:$radiusMeters,${lat.toStringAsFixed(3)},${lng.toStringAsFixed(3)})';
  return '[out:json][timeout:${kOverpassTimeout.inSeconds}];'
      '('
      'node$osmFilter$around;'
      'way$osmFilter$around;'
      'relation$osmFilter$around;'
      ');'
      'out center;';
}

/// Parses an Overpass JSON body into drop-offs sorted nearest first.
/// Accepts `lat`/`lon` (nodes) and `center.lat`/`center.lon` (ways,
/// relations); elements without either are dropped. Throws on malformed JSON.
List<DropOff> parseOverpass(String json, double fromLat, double fromLng) {
  final decoded = jsonDecode(json) as Map<String, dynamic>;
  final elements = (decoded['elements'] as List?) ?? const [];
  final out = <DropOff>[];
  for (final raw in elements) {
    if (raw is! Map<String, dynamic>) continue;
    final center = raw['center'];
    final lat =
        _num(raw['lat']) ?? (center is Map ? _num(center['lat']) : null);
    final lon =
        _num(raw['lon']) ?? (center is Map ? _num(center['lon']) : null);
    if (lat == null || lon == null) continue;
    final tags = (raw['tags'] as Map?)?.cast<String, dynamic>() ?? const {};
    out.add(
      DropOff(
        name: _name(tags),
        lat: lat,
        lng: lon,
        address: _address(tags),
        distanceMeters: haversineMeters(fromLat, fromLng, lat, lon),
        source: 'OpenStreetMap',
      ),
    );
  }
  out.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
  return out;
}

double? _num(Object? v) => v is num ? v.toDouble() : null;

String _name(Map<String, dynamic> tags) {
  for (final k in ['name', 'operator', 'brand']) {
    final v = tags[k];
    if (v is String && v.trim().isNotEmpty) return v.trim();
  }
  return 'Drop-off location';
}

String? _address(Map<String, dynamic> tags) {
  final full = tags['addr:full'];
  if (full is String && full.trim().isNotEmpty) return full.trim();
  final number = tags['addr:housenumber'];
  final street = tags['addr:street'];
  final city = tags['addr:city'];
  final first = [
    if (number is String && number.isNotEmpty) number,
    if (street is String && street.isNotEmpty) street,
  ].join(' ');
  final parts = [
    if (first.isNotEmpty) first,
    if (city is String && city.isNotEmpty) city,
  ];
  return parts.isEmpty ? null : parts.join(', ');
}

/// Great-circle distance in meters.
double haversineMeters(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  double rad(double d) => d * pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a =
      pow(sin(dLat / 2), 2) +
      cos(rad(lat1)) * cos(rad(lat2)) * pow(sin(dLng / 2), 2);
  return 2 * r * asin(min(1.0, sqrt(a)));
}

class DropOffRepo {
  const DropOffRepo({
    required this.client,
    required this.rules,
    required this.loadAsset,
    this.now = DateTime.now,
    this.radiusMeters = kSearchRadiusMeters,
  });

  final http.Client client;
  final RuleBook rules;
  final Future<String> Function(String assetPath) loadAsset;

  /// Clock used to expire dated seed entries (`validUntil`). Injectable for
  /// tests.
  final DateTime Function() now;

  /// Overpass search radius (Settings > "Search distance").
  final int radiusMeters;

  /// Nearest drop-offs for [key] (a rule id or [kPantryKey]). Tries Overpass
  /// first, then the bundled seed. Returns `[]` only when both are empty.
  Future<List<DropOff>> nearest(
    String key,
    double lat,
    double lng, {
    int limit = 5,
  }) async {
    final filter = key == kPantryKey
        ? kPantryOsmFilter
        : (rules.byId(key)?.osmFilter ?? '');

    if (filter.isNotEmpty) {
      final live = await _overpass(filter, lat, lng);
      if (live.isNotEmpty) return live.take(limit).toList();
    }
    return _seed(key, lat, lng, limit);
  }

  Future<List<DropOff>> _overpass(String filter, double lat, double lng) async {
    try {
      final response = await client
          .post(
            Uri.parse(kOverpassUrl),
            headers: const {'User-Agent': _userAgent},
            body: {'data': buildOverpassQuery(filter, lat, lng, radiusMeters)},
          )
          .timeout(kOverpassTimeout);
      if (response.statusCode != 200) return const [];
      return parseOverpass(response.body, lat, lng);
    } catch (_) {
      return const [];
    }
  }

  Future<List<DropOff>> _seed(
    String key,
    double lat,
    double lng,
    int limit,
  ) async {
    try {
      final asset = key == kPantryKey ? kPantrySeedAsset : kDropoffSeedAsset;
      final list = jsonDecode(await loadAsset(asset)) as List;
      final clock = now();
      final today = DateTime(clock.year, clock.month, clock.day);
      final out = <DropOff>[];
      for (final raw in list.cast<Map<String, dynamic>>()) {
        if (_expired(raw['validUntil'], today)) continue;
        final cats = (raw['categories'] as List?)?.cast<String>() ?? const [];
        if (!cats.contains(key)) continue;
        final eLat = (raw['lat'] as num).toDouble();
        final eLng = (raw['lng'] as num).toDouble();
        final distance = haversineMeters(lat, lng, eLat, eLng);
        if (distance > kSeedMaxDistanceMeters) continue;
        out.add(
          DropOff(
            name: raw['name'] as String,
            lat: eLat,
            lng: eLng,
            address: raw['address'] as String?,
            distanceMeters: distance,
            source: raw['source'] as String,
          ),
        );
      }
      out.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
      return out.take(limit).toList();
    } catch (_) {
      return const [];
    }
  }

  /// True when a seed entry's optional ISO `validUntil` date is before
  /// [today]. A missing value never expires; an unparseable one is treated as
  /// expired so a bad entry is never shown as current.
  static bool _expired(Object? validUntil, DateTime today) {
    if (validUntil == null) return false;
    final until = validUntil is String ? DateTime.tryParse(validUntil) : null;
    if (until == null) return true;
    return DateTime(until.year, until.month, until.day).isBefore(today);
  }
}
