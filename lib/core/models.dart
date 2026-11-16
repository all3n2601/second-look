enum ItemKind {
  food,
  object,
  hazardous,
  unknown;

  static ItemKind parse(Object? value) {
    for (final k in ItemKind.values) {
      if (k.name == value) return k;
    }
    return ItemKind.unknown;
  }
}

enum Condition {
  good('good'),
  fair('fair'),
  poor('poor'),
  na('n/a');

  const Condition(this.wire);

  /// The string used in the LLM output contract.
  final String wire;

  static Condition parse(Object? value) {
    for (final c in Condition.values) {
      if (c.wire == value) return c;
    }
    return Condition.na;
  }
}

enum Tier { use, give, toss }

class ScanResult {
  const ScanResult({
    required this.itemName,
    required this.kind,
    required this.categoryId,
    required this.confidence,
    required this.condition,
    required this.daysLeft,
    required this.reusable,
  });

  final String itemName;
  final ItemKind kind;
  final String categoryId;
  final double confidence;
  final Condition condition;
  final int? daysLeft;
  final bool reusable;

  factory ScanResult.fromJson(Map<String, dynamic> json) => ScanResult(
        itemName: json['item_name'] as String,
        kind: ItemKind.parse(json['kind']),
        categoryId: json['category_id'] as String,
        confidence: (json['confidence'] as num).toDouble(),
        condition: Condition.parse(json['condition']),
        daysLeft: (json['days_left'] as num?)?.toInt(),
        reusable: json['reusable'] as bool,
      );

  Map<String, dynamic> toJson() => {
        'item_name': itemName,
        'kind': kind.name,
        'category_id': categoryId,
        'confidence': confidence,
        'condition': condition.wire,
        'days_left': daysLeft,
        'reusable': reusable,
      };
}

class ActionOption {
  const ActionOption({
    required this.tier,
    required this.title,
    required this.subtitle,
  });

  final Tier tier;
  final String title;
  final String subtitle;
}

/// A place that accepts an item: from Overpass (OpenStreetMap) or the
/// bundled seed lists.
class DropOff {
  const DropOff({
    required this.name,
    required this.lat,
    required this.lng,
    required this.address,
    required this.distanceMeters,
    required this.source,
  });

  final String name;
  final double lat;
  final double lng;
  final String? address;
  final double distanceMeters;

  /// `OpenStreetMap` for live results, otherwise the URL the seed entry was
  /// taken from.
  final String source;
}

/// An open swap-board listing. [distanceMeters] is set when it came from a
/// nearby search.
class Listing {
  const Listing({
    required this.id,
    required this.title,
    this.photoUrl,
    required this.categoryId,
    required this.lat,
    required this.lng,
    required this.isDemo,
    this.distanceMeters,
  });

  final String id;
  final String title;
  final String? photoUrl;
  final String categoryId;
  final double lat;
  final double lng;
  final bool isDemo;
  final double? distanceMeters;

  /// Parses a row of the `nearby_listings` RPC (`distance_m` in meters).
  factory Listing.fromJson(Map<String, dynamic> json) => Listing(
    id: json['id'] as String,
    title: json['title'] as String,
    photoUrl: json['photo_url'] as String?,
    categoryId: json['category_id'] as String,
    lat: (json['lat'] as num).toDouble(),
    lng: (json['lng'] as num).toDouble(),
    isDemo: (json['is_demo'] as bool?) ?? false,
    distanceMeters: (json['distance_m'] as num?)?.toDouble(),
  );
}

/// Outcome of claiming a listing. The RPC's `unavailable` and `not_found`
/// both map to [unavailable].
enum ClaimResult { claimed, alreadyClaimed, unavailable }
