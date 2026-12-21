import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Soft inline message box (tip, warning, error). Replaces the old banner.
/// Defaults to amber ("good to know"); use [PebbleNotice.error] for failures
/// and [PebbleNotice.tip] for a neutral hint.
class PebbleNotice extends StatelessWidget {
  const PebbleNotice({
    super.key,
    required this.text,
    this.emoji,
    this.icon,
    this.tint = Tokens.tossTint,
    this.ink = Tokens.onToss,
    this.action,
  });

  const PebbleNotice.error({
    super.key,
    required this.text,
    this.emoji,
    this.icon = Icons.error_outline_rounded,
    this.action,
  }) : tint = Tokens.errorTint,
       ink = Tokens.error;

  const PebbleNotice.tip({
    super.key,
    required this.text,
    this.emoji,
    this.icon,
    this.action,
  }) : tint = Tokens.surface,
       ink = Tokens.ink;

  final String text;
  final String? emoji;
  final IconData? icon;
  final Color tint;
  final Color ink;

  /// Optional trailing widget, e.g. a text button.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (emoji != null) ...[
            Text(emoji!, style: const TextStyle(fontSize: 18, height: 1.3)),
            const SizedBox(width: 10),
          ] else if (icon != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 20, color: ink),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: FontWeight.w700,
                fontSize: 14,
                height: 1.4,
                color: ink,
              ),
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), action!],
        ],
      ),
    );
  }
}
