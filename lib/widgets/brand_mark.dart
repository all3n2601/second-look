import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// The Second Look logo: the app icon, rounded, with a soft blue shadow.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 48});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Second Look logo',
      image: true,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.26),
          boxShadow: Tokens.shadow(
            Tokens.give,
            blur: size * 0.4,
            dy: size * 0.12,
            alpha: 0.28,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(size * 0.26),
          child: Image.asset(
            'assets/icon/icon.png',
            width: size,
            height: size,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
          ),
        ),
      ),
    );
  }
}

/// Logo plus the "Second Look" wordmark, for splash, login and About.
class BrandLockup extends StatelessWidget {
  const BrandLockup({
    super.key,
    this.markSize = 56,
    this.axis = Axis.horizontal,
    this.tagline,
  });

  final double markSize;
  final Axis axis;
  final String? tagline;

  @override
  Widget build(BuildContext context) {
    final vertical = axis == Axis.vertical;
    final text = Column(
      crossAxisAlignment: vertical
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Second Look',
          textAlign: vertical ? TextAlign.center : TextAlign.start,
          style: TextStyle(
            fontFamily: Tokens.fontFamily,
            fontWeight: FontWeight.w900,
            fontSize: markSize * (vertical ? 0.62 : 0.5),
            color: Tokens.ink,
            height: 1.1,
          ),
        ),
        if (tagline != null)
          Text(
            tagline!,
            textAlign: vertical ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w700,
              fontSize: markSize * 0.26,
              color: Tokens.muted,
            ),
          ),
      ],
    );
    final gap = SizedBox(width: markSize * 0.28, height: markSize * 0.28);
    return Flex(
      direction: axis,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        BrandMark(size: markSize),
        gap,
        // Flexible so the wordmark wraps instead of overflowing at large text.
        if (vertical) text else Flexible(child: text),
      ],
    );
  }
}
