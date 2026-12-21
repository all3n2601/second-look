import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/motion.dart';
import '../theme/tokens.dart';

/// Rounded progress bar. [value] is 0..1. Decorative unless [semanticLabel]
/// is given.
class PebbleProgressBar extends StatelessWidget {
  const PebbleProgressBar({
    super.key,
    required this.value,
    this.color = Tokens.use,
    this.trackColor,
    this.height = 10,
    this.semanticLabel,
  });

  final double value;
  final Color color;

  /// Defaults to [color] at 25% opacity.
  final Color? trackColor;
  final double height;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: trackColor ?? color.withValues(alpha: 0.25),
              ),
            ),
            Positioned.fill(
              child: AnimatedFractionallySizedBox(
                duration: motionDuration(
                  context,
                  const Duration(milliseconds: 500),
                ),
                curve: Curves.easeOutCubic,
                alignment: Alignment.centerLeft,
                widthFactor: v,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(height),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: bar);
    return Semantics(
      label: semanticLabel,
      value: '${(v * 100).round()}%',
      child: bar,
    );
  }
}

class PebbleRingSegment {
  const PebbleRingSegment(this.value, this.color);

  /// Relative weight (any non-negative number).
  final double value;
  final Color color;
}

/// Donut chart in the tier colours with [child] in the middle. Animates
/// sweeping in once (skipped with reduce motion). With no positive segments
/// it draws a quiet empty track.
class PebbleRing extends StatelessWidget {
  const PebbleRing({
    super.key,
    required this.segments,
    this.size = 196,
    this.thickness = 22,
    this.child,
    this.semanticLabel,
  });

  final List<PebbleRingSegment> segments;
  final double size;
  final double thickness;
  final Widget? child;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final duration = motionDuration(context, const Duration(milliseconds: 900));
    return Semantics(
      label: semanticLabel,
      container: semanticLabel != null,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: duration == Duration.zero ? 1 : 0, end: 1),
        duration: duration,
        curve: Curves.easeOutCubic,
        builder: (context, t, _) => SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _RingPainter(segments, thickness, t),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.segments, this.thickness, this.progress);

  final List<PebbleRingSegment> segments;
  final double thickness;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(thickness / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.butt;
    final total = segments.fold<double>(0, (a, s) => a + math.max(0, s.value));
    if (total <= 0) {
      paint.color = Tokens.track;
      canvas.drawArc(arcRect, 0, math.pi * 2, false, paint);
      return;
    }
    var start = -math.pi / 2;
    final sweepTotal = math.pi * 2 * progress;
    var drawn = 0.0;
    for (final s in segments) {
      if (s.value <= 0) continue;
      final full = math.pi * 2 * (s.value / total);
      final sweep = math.min(full, sweepTotal - drawn);
      if (sweep <= 0) break;
      paint.color = s.color;
      canvas.drawArc(arcRect, start, sweep, false, paint);
      start += full;
      drawn += full;
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress ||
      old.thickness != thickness ||
      old.segments != segments;
}

/// Integer that counts up from 0 to [value] once when first shown (and
/// between values on change). Renders the final value immediately with
/// reduce motion.
class AnimatedCount extends StatelessWidget {
  const AnimatedCount({
    super.key,
    required this.value,
    this.style,
    this.duration = const Duration(milliseconds: 800),
    this.textAlign,
  });

  final int value;
  final TextStyle? style;
  final Duration duration;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final d = motionDuration(context, duration);
    return TweenAnimationBuilder<double>(
      tween: Tween(
        begin: d == Duration.zero ? value.toDouble() : 0,
        end: value.toDouble(),
      ),
      duration: d,
      curve: Curves.easeOutCubic,
      builder: (context, v, _) =>
          Text('${v.round()}', style: style, textAlign: textAlign),
    );
  }
}
