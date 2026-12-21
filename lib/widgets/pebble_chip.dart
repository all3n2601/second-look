import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'pebble_card.dart';

/// Small pill label. Static by default (white, muted text); pass [onTap] and
/// [selected] to use it as a filter/choice chip.
class PebbleChip extends StatelessWidget {
  const PebbleChip({
    super.key,
    required this.label,
    this.icon,
    this.emoji,
    this.selected = false,
    this.onTap,
    this.tint,
    this.ink,
  });

  final String label;
  final IconData? icon;
  final String? emoji;
  final bool selected;
  final VoidCallback? onTap;

  /// Background override (e.g. a tier tint) when not selected.
  final Color? tint;

  /// Text colour override (e.g. a tier ink).
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final bg = selected ? Tokens.ink : (tint ?? Tokens.surface);
    final fg = selected ? Colors.white : (ink ?? Tokens.muted);
    final chip = Container(
      constraints: BoxConstraints(
        minHeight: onTap != null ? Tokens.minTap : 30,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(Tokens.rPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (emoji != null) ...[
            Text(emoji!, style: const TextStyle(fontSize: 14, height: 1)),
            const SizedBox(width: 6),
          ],
          if (icon != null) ...[
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return chip;
    return PressScale(
      onTap: onTap,
      semanticLabel: label,
      excludeSemantics: true,
      child: Align(
        alignment: Alignment.centerLeft,
        widthFactor: 1,
        child: chip,
      ),
    );
  }
}
