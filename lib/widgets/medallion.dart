import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../theme/tokens.dart';

/// Tilted rounded tile showing an emoji or the user's own photo.
class Medallion extends StatelessWidget {
  const Medallion({
    super.key,
    this.emoji,
    this.image,
    this.size = 96,
    this.tint = Tokens.tossTint,
    this.shadowColor = Tokens.toss,
    this.tiltDegrees = -6,
    this.semanticLabel,
  }) : assert(emoji != null || image != null);

  /// Tinted medallion for a tier.
  Medallion.tier({
    super.key,
    required Tier tier,
    this.emoji,
    this.image,
    this.size = 96,
    this.tiltDegrees = -6,
    this.semanticLabel,
  }) : tint = _tint(tier),
       shadowColor = _hue(tier),
       assert(emoji != null || image != null);

  static Color _tint(Tier tier) => Tokens.tierTint(tier);
  static Color _hue(Tier tier) => Tokens.tierColor(tier);

  final String? emoji;
  final ImageProvider? image;
  final double size;
  final Color tint;
  final Color shadowColor;
  final double tiltDegrees;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final radius = size * 0.33;
    return Semantics(
      label: semanticLabel,
      image: true,
      excludeSemantics: semanticLabel != null,
      child: ExcludeSemantics(
        excluding: semanticLabel == null,
        child: Transform.rotate(
          angle: tiltDegrees * math.pi / 180,
          child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(radius),
              boxShadow: Tokens.shadow(
                shadowColor,
                blur: 22,
                dy: 10,
                alpha: 0.28,
              ),
            ),
            child: image != null
                ? Image(
                    image: image!,
                    width: size,
                    height: size,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => _emojiText(),
                  )
                : _emojiText(),
          ),
        ),
      ),
    );
  }

  Widget _emojiText() =>
      Text(emoji ?? '📦', style: TextStyle(fontSize: size * 0.54, height: 1));
}
