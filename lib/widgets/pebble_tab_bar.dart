import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'pebble_card.dart';

class PebbleTabItem {
  const PebbleTabItem({
    required this.label,
    required this.icon,
    this.selectedIcon,
    this.key,
  });

  final String label;
  final IconData icon;
  final IconData? selectedIcon;
  final Key? key;
}

/// White floating pill with the tabs inside; the selected one gets a blue
/// tint pill. Sits over content (see [clearance]).
class PebbleFloatingTabBar extends StatelessWidget {
  const PebbleFloatingTabBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  final List<PebbleTabItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  static const double barHeight = 62;
  static const double bottomGap = 18;

  /// Vertical space the bar occupies above the safe area (use as bottom
  /// padding for scrollable content; app.dart already adds this to
  /// MediaQuery padding for shell screens).
  static const double clearance = barHeight + bottomGap + 12;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: barHeight,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Tokens.surface,
        borderRadius: BorderRadius.circular(barHeight / 2),
        boxShadow: Tokens.shadow(
          const Color(0xFF2846A0),
          blur: 26,
          dy: 10,
          alpha: 0.18,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: _Tab(
                key: items[i].key,
                item: items[i],
                selected: i == currentIndex,
                onTap: () => onTap(i),
              ),
            ),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    super.key,
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final PebbleTabItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Tokens.giveInk : Tokens.muted;
    return Semantics(
      selected: selected,
      button: true,
      label: item.label,
      excludeSemantics: true,
      onTap: onTap,
      child: PressScale(
        onTap: onTap,
        scale: 0.94,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
              color: selected ? Tokens.giveTint : Colors.transparent,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected ? (item.selectedIcon ?? item.icon) : item.icon,
                  size: 22,
                  color: color,
                ),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                    height: 1.2,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
