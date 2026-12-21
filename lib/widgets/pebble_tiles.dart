import 'package:flutter/material.dart';

import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'pebble_card.dart';

TextStyle _title() => const TextStyle(
  fontFamily: Tokens.fontFamily,
  fontWeight: FontWeight.w900,
  fontSize: 16,
  height: 1.25,
  color: Tokens.ink,
);

TextStyle _sub() => const TextStyle(
  fontFamily: Tokens.fontFamily,
  fontWeight: FontWeight.w700,
  fontSize: 13.5,
  height: 1.35,
  color: Tokens.muted,
);

/// Small rounded leading tile for settings rows: an emoji or an icon on a tint.
class PebbleLeading extends StatelessWidget {
  const PebbleLeading({
    super.key,
    this.emoji,
    this.icon,
    this.tint = Tokens.giveTint,
    this.ink = Tokens.giveInk,
    this.size = 44,
  }) : assert(emoji != null || icon != null);

  final String? emoji;
  final IconData? icon;
  final Color tint;
  final Color ink;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(size * 0.34),
      ),
      child: emoji != null
          ? Text(emoji!, style: TextStyle(fontSize: size * 0.5, height: 1))
          : Icon(icon, size: size * 0.5, color: ink),
    ),
  );
}

/// Card row with a leading tile, title, optional subtitle and a switch.
class PebbleSwitchTile extends StatelessWidget {
  const PebbleSwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.leading,
    this.enabled = true,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? leading;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final active = enabled && onChanged != null;
    return Semantics(
      container: true,
      toggled: value,
      enabled: active,
      label: subtitle == null ? title : '$title. $subtitle',
      excludeSemantics: true,
      onTap: active ? () => onChanged!(!value) : null,
      child: PebbleCard(
        radius: Tokens.rCard,
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        onTap: active ? () => onChanged!(!value) : null,
        child: Opacity(
          opacity: enabled ? 1 : 0.5,
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: _title()),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle!, style: _sub()),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ExcludeSemantics(
                child: Switch(
                  value: value,
                  onChanged: active ? onChanged : null,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PebbleOption<T> {
  const PebbleOption({
    required this.value,
    required this.label,
    this.semanticLabel,
  });

  final T value;
  final String label;
  final String? semanticLabel;
}

/// Segmented pill choice: a track holding 2-4 options, the selected one
/// raised in white. Use [PebbleChoiceTile] for the titled card version.
class PebbleSegmented<T> extends StatelessWidget {
  const PebbleSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<PebbleOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Tokens.bg,
        borderRadius: BorderRadius.circular(Tokens.rPill),
      ),
      child: Row(
        children: [
          for (final o in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: o.value == value,
                label: o.semanticLabel ?? o.label,
                excludeSemantics: true,
                onTap: () => onChanged(o.value),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(o.value),
                  child: AnimatedContainer(
                    duration: motionDuration(
                      context,
                      const Duration(milliseconds: 150),
                    ),
                    constraints: const BoxConstraints(minHeight: Tokens.minTap),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 8,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: o.value == value
                          ? Tokens.surface
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(Tokens.rPill),
                      boxShadow: o.value == value
                          ? Tokens.shadow(
                              const Color(0xFF2846A0),
                              blur: 10,
                              dy: 3,
                              alpha: 0.16,
                            )
                          : null,
                    ),
                    child: Text(
                      o.label,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: Tokens.fontFamily,
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                        color: o.value == value ? Tokens.ink : Tokens.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Card with a title (and optional subtitle / leading tile) over a
/// [PebbleSegmented] choice row.
class PebbleChoiceTile<T> extends StatelessWidget {
  const PebbleChoiceTile({
    super.key,
    required this.title,
    required this.options,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.leading,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<PebbleOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return PebbleCard(
      radius: Tokens.rCard,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: _title()),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle!, style: _sub()),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          PebbleSegmented<T>(
            options: options,
            value: value,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Tappable card row that navigates somewhere (chevron at the end).
class PebbleNavTile extends StatelessWidget {
  const PebbleNavTile({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.leading,
    this.trailingText,
    this.destructive = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;

  /// Current value shown before the chevron ("Imperial").
  final String? trailingText;
  final VoidCallback? onTap;

  /// Red title, for "Delete my data" style rows.
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return PebbleCard(
      radius: Tokens.rCard,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      onTap: onTap,
      semanticLabel: [title, ?trailingText, ?subtitle].join('. '),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Tokens.minTap),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: _title().copyWith(
                      color: destructive ? Tokens.error : Tokens.ink,
                    ),
                  ),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(subtitle!, style: _sub()),
                    ),
                ],
              ),
            ),
            if (trailingText != null) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  trailingText!,
                  textAlign: TextAlign.end,
                  style: _sub().copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
            const SizedBox(width: 4),
            const Icon(
              Icons.chevron_right_rounded,
              size: 24,
              color: Tokens.faint,
            ),
          ],
        ),
      ),
    );
  }
}
