import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Sentence-case section title with an optional trailing widget or caption
/// below ("Looks" / "Privacy" in Settings, "Also nearby" on Toss).
class PebbleSectionHeader extends StatelessWidget {
  const PebbleSectionHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(4, 24, 4, 10),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontFamily: Tokens.fontFamily,
                      fontWeight: FontWeight.w900,
                      fontSize: 19,
                      height: 1.2,
                      color: Tokens.ink,
                    ),
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: const TextStyle(
                        fontFamily: Tokens.fontFamily,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        height: 1.35,
                        color: Tokens.muted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
