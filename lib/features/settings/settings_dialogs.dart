import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../../widgets/widgets.dart';
import '../about/about.dart';

const _bodyStyle = TextStyle(
  fontFamily: Tokens.fontFamily,
  fontWeight: FontWeight.w700,
  fontSize: 15.5,
  height: 1.45,
  color: Tokens.muted,
);

/// Pebble confirmation sheet. Resolves true only when the user taps the
/// confirm button; dismissing the sheet or tapping [cancelLabel] is false.
Future<bool> showConfirmSheet(
  BuildContext context, {
  required String emoji,
  required String title,
  required String body,
  required String confirmLabel,
  String cancelLabel = 'Keep it',
  bool destructive = true,
}) async {
  final ok = await showPebbleSheet<bool>(
    context,
    title: title,
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        Center(
          child: Medallion(
            emoji: emoji,
            size: 72,
            tint: destructive ? Tokens.errorTint : Tokens.giveTint,
            shadowColor: destructive ? Tokens.error : Tokens.give,
          ),
        ),
        const SizedBox(height: 16),
        Text(body, textAlign: TextAlign.center, style: _bodyStyle),
        const SizedBox(height: 22),
        PebbleButton(
          label: confirmLabel,
          color: destructive ? Tokens.error : Tokens.give,
          onPressed: () => Navigator.of(ctx).pop(true),
        ),
        const SizedBox(height: 10),
        PebbleButton(
          label: cancelLabel,
          style: PebbleButtonStyle.outline,
          onPressed: () => Navigator.of(ctx).pop(false),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Small floating confirmation ("Scan history cleared").
void showSettingsToast(
  ScaffoldMessengerState messenger,
  String message, {
  bool error = false,
}) {
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: error ? Tokens.error : Tokens.ink,
        elevation: 0,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tokens.rCard),
        ),
        duration: const Duration(seconds: 3),
        content: Text(
          message,
          style: const TextStyle(
            fontFamily: Tokens.fontFamily,
            fontWeight: FontWeight.w800,
            fontSize: 15,
            height: 1.3,
            color: Colors.white,
          ),
        ),
      ),
    );
}

/// About sheet: name, version, what the app is, the OpenStreetMap credit and a
/// way into the licences page.
Future<void> showAboutSheet(BuildContext context) {
  return showPebbleSheet<void>(
    context,
    title: 'About Second Look',
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        const Text(
          'Version $kAppVersion',
          style: TextStyle(
            fontFamily: Tokens.fontFamily,
            fontWeight: FontWeight.w800,
            fontSize: 14,
            color: Tokens.faint,
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Point your phone at something you are about to throw out and get '
          'the best thing to do with it: use it, give it away, or toss it the '
          'right way.',
          style: _bodyStyle,
        ),
        const SizedBox(height: 12),
        const Text(kOsmAttribution, style: _bodyStyle),
        const SizedBox(height: 22),
        PebbleButton(
          label: 'Open-source licences',
          style: PebbleButtonStyle.tonal,
          onPressed: () {
            Navigator.of(ctx).pop();
            showAbout(context);
          },
        ),
      ],
    ),
  );
}
