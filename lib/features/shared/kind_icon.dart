import 'package:flutter/material.dart';

import '../../core/models.dart';

/// Pictogram stand-in per item kind (the design uses per-item drawings).
IconData kindIcon(ItemKind kind) => switch (kind) {
  ItemKind.food => Icons.restaurant,
  ItemKind.hazardous => Icons.warning_amber_rounded,
  ItemKind.object => Icons.inventory_2_outlined,
  ItemKind.unknown => Icons.help_outline,
};

/// Emoji stand-in per item kind, for a category whose rule has no emoji.
String kindEmoji(ItemKind kind) => switch (kind) {
  ItemKind.food => '🍎',
  ItemKind.hazardous => '⚠️',
  ItemKind.object => '📦',
  ItemKind.unknown => '❔',
};
