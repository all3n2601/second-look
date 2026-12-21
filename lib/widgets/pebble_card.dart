import 'package:flutter/material.dart';

import '../theme/motion.dart';
import '../theme/tokens.dart';

/// Wraps [child] with a tactile press state (a quick 0.97 scale) and tap
/// handling. Used by every tappable Pebble surface.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.scale = 0.97,
    this.excludeSemantics = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final double scale;

  /// True when [semanticLabel] should replace the child's own semantics.
  final bool excludeSemantics;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    Widget body = AnimatedScale(
      scale: _down && enabled ? widget.scale : 1,
      duration: motionDuration(context, const Duration(milliseconds: 90)),
      curve: Curves.easeOut,
      child: widget.child,
    );
    if (!enabled) return body;
    body = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      child: body,
    );
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      excludeSemantics: widget.excludeSemantics,
      onTap: widget.onTap,
      child: body,
    );
  }
}

/// White (or tinted) rounded surface with a soft coloured shadow. Pass
/// [onTap] to make it a tappable card with a press state.
class PebbleCard extends StatelessWidget {
  const PebbleCard({
    super.key,
    required this.child,
    this.color = Tokens.surface,
    this.radius = Tokens.rCardLg,
    this.padding = const EdgeInsets.all(18),
    this.shadowColor,
    this.shadow = true,
    this.onTap,
    this.semanticLabel,
    this.margin,
  });

  final Widget child;
  final Color color;

  /// 22-26 list cards, 30 hero cards ([Tokens.rHero]).
  final double radius;
  final EdgeInsetsGeometry padding;

  /// Hue of the shadow; defaults to a cool blue. Pass the tier colour for a
  /// coloured hero card.
  final Color? shadowColor;
  final bool shadow;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    Widget card = Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: !shadow
            ? null
            : shadowColor == null
            ? Tokens.cardShadow
            : Tokens.shadow(shadowColor!, blur: 26, dy: 12, alpha: 0.32),
      ),
      child: child,
    );
    if (onTap != null) {
      card = PressScale(
        onTap: onTap,
        semanticLabel: semanticLabel,
        scale: 0.98,
        child: card,
      );
    } else if (semanticLabel != null) {
      card = Semantics(label: semanticLabel, container: true, child: card);
    }
    return card;
  }
}
