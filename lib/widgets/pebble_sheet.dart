import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Pebble bottom sheet: white, 34pt top corners, drag handle, safe-area aware,
/// scrolls when the content (or large text) outgrows the screen. Returns what
/// the sheet pops with.
Future<T?> showPebbleSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? title,
  bool dismissible = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: dismissible,
    enableDrag: dismissible,
    backgroundColor: Tokens.surface,
    barrierColor: Tokens.ink.withValues(alpha: 0.35),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(Tokens.rSheet)),
    ),
    builder: (ctx) => PebbleSheet(title: title, child: builder(ctx)),
  );
}

/// The sheet's chrome (handle, optional title, padding). Exposed so a sheet
/// can be pumped in tests or embedded.
class PebbleSheet extends StatelessWidget {
  const PebbleSheet({super.key, required this.child, this.title});

  final Widget child;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 10, 20, 20 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: Tokens.track,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(top: 18, bottom: 4),
              child: Semantics(
                header: true,
                child: Text(
                  title!,
                  style: const TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w900,
                    fontSize: 24,
                    height: 1.15,
                    color: Tokens.ink,
                  ),
                ),
              ),
            )
          else
            const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}
