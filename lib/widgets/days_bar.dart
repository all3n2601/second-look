import 'package:flutter/material.dart';

/// Number of segments in [DaysBar].
const int kDaysBarSegments = 5;

/// Five-segment "time left" bar for food on a tier-coloured card: the first
/// `min(daysLeft, 5)` segments are filled. Pebble style: fully rounded pills,
/// unfilled segments at 35% of [color]. Decorative (the days-left text next to
/// it carries the meaning), so it is hidden from semantics.
class DaysBar extends StatelessWidget {
  const DaysBar({super.key, required this.daysLeft, required this.color});

  final int daysLeft;

  /// Fill colour; the empty segments use the same colour at 35% opacity.
  final Color color;

  @override
  Widget build(BuildContext context) {
    final filled = daysLeft.clamp(0, kDaysBarSegments);
    return ExcludeSemantics(
      child: Row(
        key: const ValueKey('days-bar'),
        children: [
          for (var i = 0; i < kDaysBarSegments; i++) ...[
            if (i > 0) const SizedBox(width: 5),
            Expanded(
              child: Container(
                key: const ValueKey('days-seg'),
                height: 10,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: i < filled
                    ? DecoratedBox(
                        key: const ValueKey('days-seg-on'),
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(5),
                        ),
                      )
                    : null,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
