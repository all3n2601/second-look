import 'dart:convert';

import 'package:flutter/services.dart';

import 'models.dart';

/// One curated disposal category. The LLM only ever picks an [id]; all
/// guidance text comes from `assets/disposal_rules.json`.
class DisposalRule {
  const DisposalRule({
    required this.id,
    required this.name,
    required this.kind,
    this.emoji = '',
    this.headline = '',
    required this.hazard,
    required this.guidance,
    required this.osmFilter,
    required this.reuseTip,
    required this.kgPerItem,
    required this.co2ePerItem,
    required this.source,
    this.nearbyCaveat,
    this.divertsFromTrash = true,
  });

  final String id;
  final String name;
  final ItemKind kind;

  /// One emoji for the category's rounded tile. Empty if the data lacks one.
  final String emoji;

  /// One-sentence answer (at most 60 characters) written from [guidance].
  /// Empty if the data lacks one; callers fall back to the guidance text.
  final String headline;
  final String hazard;
  final String guidance;

  /// Overpass tag filter for valid drop-offs, e.g.
  /// `["amenity"="recycling"]["recycling:batteries"="yes"]`. Empty when no
  /// drop-off search applies (for example items that may go in household
  /// trash).
  final String osmFilter;
  final String? reuseTip;
  final double kgPerItem;
  final double co2ePerItem;

  /// URL of the official page the guidance was taken from.
  final String source;

  /// Optional one-line caveat shown above the drop-off list when [osmFilter]
  /// is only a proxy (for example every pharmacy) rather than a tag meaning
  /// "accepts this item".
  final String? nearbyCaveat;

  /// False when the guidance itself sends the item to household trash (for
  /// example alkaline batteries). Tossing such an item keeps nothing out of
  /// the trash, so it counts zero kg and zero CO2e and is not logged.
  final bool divertsFromTrash;

  static String _text(Object? v) => v is String ? v.trim() : '';

  factory DisposalRule.fromJson(Map<String, dynamic> json) => DisposalRule(
    id: json['id'] as String,
    name: json['name'] as String,
    kind: ItemKind.parse(json['kind']),
    emoji: _text(json['emoji']),
    headline: _text(json['headline']),
    hazard: json['hazard'] as String,
    guidance: json['guidance'] as String,
    osmFilter: (json['osmFilter'] as String?) ?? '',
    reuseTip: json['reuseTip'] as String?,
    kgPerItem: (json['kgPerItem'] as num).toDouble(),
    co2ePerItem: (json['co2ePerItem'] as num).toDouble(),
    source: json['source'] as String,
    nearbyCaveat: json['nearbyCaveat'] as String?,
    divertsFromTrash: (json['divertsFromTrash'] as bool?) ?? true,
  );
}

class RuleBook {
  RuleBook._(this.method, List<DisposalRule> rules)
    : _rules = List.unmodifiable(rules),
      _byId = {for (final r in rules) r.id: r};

  static const assetPath = 'assets/disposal_rules.json';

  /// How the kg and CO2e per-item values were estimated.
  final String method;
  final List<DisposalRule> _rules;
  final Map<String, DisposalRule> _byId;

  static Future<RuleBook> load(AssetBundle bundle) async =>
      RuleBook.fromJson(await bundle.loadString(assetPath));

  factory RuleBook.fromJson(String json) {
    final decoded = jsonDecode(json) as Map<String, dynamic>;
    final rules = (decoded['rules'] as List)
        .map((e) => DisposalRule.fromJson(e as Map<String, dynamic>))
        .toList();
    return RuleBook._((decoded['method'] as String?) ?? '', rules);
  }

  DisposalRule? byId(String id) => _byId[id];

  List<DisposalRule> get all => _rules;
}
