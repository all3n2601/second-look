import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/models.dart';
import '../theme/tokens.dart';
import 'pebble_card.dart';

enum PebbleButtonStyle { filled, tonal, outline }

/// Full-width pill button. [tier] colours it with the tier palette (filled:
/// solid tier colour with its readable text colour; tonal: tint with tier ink;
/// outline: tier ink). Without [tier], [color] (default ink) is the hue.
/// A null [onPressed] renders it disabled; [loading] shows a spinner and
/// ignores taps.
class PebbleButton extends StatelessWidget {
  const PebbleButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.style = PebbleButtonStyle.filled,
    this.tier,
    this.color,
    this.icon,
    this.expand = true,
    this.loading = false,
    this.height = 54,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final PebbleButtonStyle style;
  final Tier? tier;
  final Color? color;
  final IconData? icon;
  final bool expand;
  final bool loading;
  final double height;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final hue = tier != null ? Tokens.tierColor(tier!) : (color ?? Tokens.ink);
    final ink = tier != null ? Tokens.tierInk(tier!) : (color ?? Tokens.ink);
    final tint = tier != null ? Tokens.tierTint(tier!) : Tokens.track;
    final (
      Color bg,
      Color fg,
      List<BoxShadow>? shadow,
      Border? border,
    ) = switch (style) {
      PebbleButtonStyle.filled => (
        hue,
        tier != null ? Tokens.onTier(tier!) : Colors.white,
        Tokens.shadow(hue, blur: 16, dy: 8, alpha: 0.30),
        null,
      ),
      PebbleButtonStyle.tonal => (tint, ink, null, null),
      PebbleButtonStyle.outline => (
        Colors.transparent,
        ink,
        null,
        Border.all(color: ink, width: 2),
      ),
    };
    final enabled = onPressed != null && !loading;
    final textStyle = TextStyle(
      fontFamily: Tokens.fontFamily,
      fontWeight: FontWeight.w900,
      fontSize: 17,
      color: fg,
    );
    Widget content = loading
        ? SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 3, color: fg),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 22, color: fg),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  style: textStyle,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );
    final body = Opacity(
      opacity: onPressed == null ? 0.45 : 1,
      child: Container(
        constraints: BoxConstraints(minHeight: height, minWidth: 64),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(Tokens.rPill),
          boxShadow: enabled ? shadow : null,
          border: border,
        ),
        child: content,
      ),
    );
    final pressable = PressScale(
      onTap: enabled ? onPressed : null,
      child: body,
    );
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      onTap: enabled ? onPressed : null,
      child: expand
          ? SizedBox(width: double.infinity, child: pressable)
          : IntrinsicWidth(child: pressable),
    );
  }
}

/// 44pt round white icon button (back, gear, ...).
class PebbleIconButton extends StatelessWidget {
  const PebbleIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.semanticLabel,
    this.color = Tokens.surface,
    this.iconColor = Tokens.ink,
    this.size = 44,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String semanticLabel;
  final Color color;
  final Color iconColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onPressed,
      child: PressScale(
        onTap: onPressed,
        scale: 0.92,
        child: Container(
          width: size < Tokens.minTap ? Tokens.minTap : size,
          height: size < Tokens.minTap ? Tokens.minTap : size,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: Tokens.shadow(
              const Color(0xFF2846A0),
              blur: 12,
              dy: 4,
              alpha: 0.14,
            ),
          ),
          child: Icon(icon, size: 22, color: iconColor),
        ),
      ),
    );
  }
}

/// Round white back button. Defaults to popping the current route.
class PebbleBackButton extends StatelessWidget {
  const PebbleBackButton({super.key, this.onPressed, this.icon});

  final VoidCallback? onPressed;

  /// Override for a "close" X.
  final IconData? icon;

  @override
  Widget build(BuildContext context) => PebbleIconButton(
    icon: icon ?? Icons.arrow_back_ios_new_rounded,
    semanticLabel: icon == null ? 'Back' : 'Close',
    onPressed:
        onPressed ??
        () {
          final nav = Navigator.of(context);
          if (nav.canPop()) {
            nav.maybePop();
          } else {
            context.go('/scan');
          }
        },
  );
}

/// Round gear button that opens `/settings`. Put it in each main screen's
/// header.
class PebbleGearButton extends StatelessWidget {
  const PebbleGearButton({super.key});

  static const Key buttonKey = ValueKey('settings-gear');

  @override
  Widget build(BuildContext context) => PebbleIconButton(
    key: buttonKey,
    icon: Icons.settings_rounded,
    semanticLabel: 'Settings',
    onPressed: () => context.push('/settings'),
  );
}
