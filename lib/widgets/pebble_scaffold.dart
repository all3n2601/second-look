import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'pebble_button.dart';

/// Pebble page: pale blue ground, safe area, optional round back button +
/// title header, a scrolling body and an optional pinned [bottom] (primary
/// action). With [scroll] false the body is laid out as-is and must manage its
/// own scrolling (lists, maps).
///
/// Screens inside the tab shell already get bottom clearance for the floating
/// tab bar through MediaQuery padding, so no extra handling is needed there.
class PebbleScaffold extends StatelessWidget {
  const PebbleScaffold({
    super.key,
    required this.body,
    this.title,
    this.subtitle,
    this.showBack = false,
    this.onBack,
    this.actions = const [],
    this.bottom,
    this.scroll = true,
    this.padding = const EdgeInsets.fromLTRB(
      Tokens.pagePad,
      8,
      Tokens.pagePad,
      24,
    ),
    this.backgroundColor = Tokens.bg,
    this.resizeToAvoidBottomInset = true,
  });

  final Widget body;

  /// Big headline in the header row (also the screen's semantic header).
  final String? title;
  final String? subtitle;
  final bool showBack;
  final VoidCallback? onBack;

  /// Right-side header widgets (e.g. [PebbleGearButton]).
  final List<Widget> actions;

  /// Pinned under the body, above the safe area (e.g. a [PebbleButton]).
  final Widget? bottom;
  final bool scroll;
  final EdgeInsetsGeometry padding;
  final Color backgroundColor;
  final bool resizeToAvoidBottomInset;

  @override
  Widget build(BuildContext context) {
    final hasHeader = title != null || showBack || actions.isNotEmpty;
    final Widget content = scroll
        ? SingleChildScrollView(padding: padding, child: body)
        : Padding(padding: padding, child: body);
    return Scaffold(
      backgroundColor: backgroundColor,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      body: SafeArea(
        bottom: bottom != null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasHeader)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Tokens.pagePad,
                  10,
                  Tokens.pagePad,
                  0,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (showBack) ...[
                      PebbleBackButton(onPressed: onBack),
                      const SizedBox(width: 14),
                    ],
                    Expanded(
                      child: title == null
                          ? const SizedBox.shrink()
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Semantics(
                                  header: true,
                                  child: Text(
                                    title!,
                                    style: const TextStyle(
                                      fontFamily: Tokens.fontFamily,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 27,
                                      height: 1.12,
                                      color: Tokens.ink,
                                    ),
                                  ),
                                ),
                                if (subtitle != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      subtitle!,
                                      style: const TextStyle(
                                        fontFamily: Tokens.fontFamily,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                        height: 1.35,
                                        color: Tokens.muted,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                    ),
                    for (final a in actions) ...[const SizedBox(width: 10), a],
                  ],
                ),
              ),
            Expanded(child: content),
            if (bottom != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Tokens.pagePad,
                  8,
                  Tokens.pagePad,
                  12,
                ),
                child: bottom,
              ),
          ],
        ),
      ),
    );
  }
}
