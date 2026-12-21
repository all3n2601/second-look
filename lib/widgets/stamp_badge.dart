import 'package:flutter/material.dart';

import '../core/models.dart';
import '../theme/tokens.dart';

/// DEPRECATED: Pebble has no stamps; kept only until the screens migrate.
///
/// [tiny] is the single-ring variant used on the Impact stamp sheet.
enum StampSize { tiny, small, large }

/// Rubber-stamp verdict label (USE / GIVE / TOSS), rotated -3 degrees with a
/// double border. Thunks in from 1.9x on first build; tap replays.
class StampBadge extends StatefulWidget {
  const StampBadge({
    super.key,
    required this.tier,
    this.size = StampSize.large,
    this.animate = true,
    this.color,
  });

  final Tier tier;
  final StampSize size;
  final bool animate;

  /// Ink color override, e.g. on a tier-colored card. Defaults to the tier's
  /// stamp color.
  final Color? color;

  @visibleForTesting
  static const Key rotateKey = ValueKey('stamp-rotate');
  @visibleForTesting
  static const Key scaleKey = ValueKey('stamp-scale');

  static const double restAngle = -3 * 3.141592653589793 / 180;
  static const Duration duration = Duration(milliseconds: 300);

  @override
  State<StampBadge> createState() => _StampBadgeState();
}

class _StampBadgeState extends State<StampBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: StampBadge.duration,
  );
  late final Animation<double> _scale = Tween<double>(begin: 1.9, end: 1.0)
      .animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Cubic(0.2, 0.9, 0.3, 1),
        ),
      );
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.55, curve: Curves.easeOut),
  );
  bool _started = false;

  bool get _reduced => MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  bool get _canAnimate => widget.animate && !_reduced;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _canAnimate ? _controller.forward(from: 0) : _controller.value = 1;
    } else if (!_canAnimate && _controller.isAnimating) {
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(StampBadge old) {
    super.didUpdateWidget(old);
    if (!_canAnimate) _controller.value = 1;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _replay() {
    if (_canAnimate) _controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final large = size == StampSize.large;
    final tiny = size == StampSize.tiny;
    final color = widget.color ?? Tokens.stampColor(widget.tier);
    final label = widget.tier.name.toUpperCase();

    final double fontSize = large ? 40 : (tiny ? 15 : 22);
    final double border = large ? 3 : 2;
    final double outline = large ? 2 : 1.5;
    final double gap = large ? 2 : 1.5;
    final padding = large
        ? const EdgeInsets.fromLTRB(12, 3, 12, 1)
        : tiny
        ? const EdgeInsets.fromLTRB(5, 1, 5, 0)
        : const EdgeInsets.fromLTRB(8, 2, 8, 0);

    final inner = Container(
      decoration: BoxDecoration(
        border: Border.all(color: color, width: border),
        borderRadius: BorderRadius.circular(4),
      ),
      padding: padding,
      child: Text(
        label,
        style: TextStyle(
          fontFamily: Tokens.displayFont,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          fontVariations: const [FontVariation('wght', 900)],
          height: 1,
          letterSpacing: fontSize * 0.05,
          color: color,
        ),
      ),
    );

    // The tiny stamp drops the outer ring, like the design's `.stamp.xs`.
    final stamp = tiny
        ? inner
        : Container(
            decoration: BoxDecoration(
              border: Border.all(color: color, width: outline),
              borderRadius: BorderRadius.circular(4 + gap + outline),
            ),
            padding: EdgeInsets.all(gap),
            child: inner,
          );

    return Semantics(
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _replay,
        child: Transform.rotate(
          key: StampBadge.rotateKey,
          angle: StampBadge.restAngle,
          child: AnimatedBuilder(
            animation: _controller,
            child: ExcludeSemantics(child: stamp),
            builder: (context, child) => Opacity(
              opacity: _opacity.value.clamp(0.0, 1.0),
              child: Transform.scale(
                key: StampBadge.scaleKey,
                scale: _scale.value,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
