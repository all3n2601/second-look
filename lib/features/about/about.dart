import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../../widgets/widgets.dart';

/// Matches `version:` in pubspec.yaml (a test keeps the two equal).
const String kAppVersion = '1.0.0+1';

/// Required credit for OpenStreetMap data (drop-offs, pantries, map tiles).
const String kOsmAttribution =
    'Map data © OpenStreetMap contributors (ODbL, openstreetmap.org/copyright).';

const _fontLicenses = {'Nunito': 'assets/fonts/OFL-Nunito.txt'};

/// Adds the bundled fonts' SIL OFL texts to Flutter's license registry so
/// they appear on the standard license page. Call once at startup.
void registerFontLicenses(AssetBundle bundle) {
  LicenseRegistry.addLicense(() async* {
    for (final e in _fontLicenses.entries) {
      final text = await bundle.loadString(e.value);
      yield LicenseEntryWithLineBreaks([e.key], text);
    }
  });
}

/// Opens the About sheet: version, how the app works, where the data comes
/// from, a link to the licence page and a short privacy summary.
Future<void> showAbout(BuildContext context) =>
    showPebbleSheet<void>(context, builder: (_) => const AboutSheet());

/// Flutter's standard license page, headed with the app name, version and
/// the OpenStreetMap credit.
void showLicences(BuildContext context) {
  showLicensePage(
    context: context,
    applicationName: 'Second Look',
    applicationVersion: kAppVersion,
    applicationLegalese: kOsmAttribution,
  );
}

/// Key of the "Licences and credits" row in the About sheet.
const Key kAboutLicencesKey = ValueKey('about-licences');

TextStyle _body() => const TextStyle(
  fontFamily: Tokens.fontFamily,
  fontWeight: FontWeight.w700,
  fontSize: 15,
  height: 1.4,
  color: Tokens.muted,
);

/// Content of the About sheet (shown inside [showPebbleSheet], which supplies
/// the handle and scrolling).
class AboutSheet extends StatelessWidget {
  const AboutSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Medallion(
              emoji: '👀',
              size: 64,
              tint: Tokens.giveTint,
              shadowColor: Tokens.give,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: const Text(
                      'Second Look',
                      style: TextStyle(
                        fontFamily: Tokens.fontFamily,
                        fontWeight: FontWeight.w900,
                        fontSize: 26,
                        height: 1.1,
                        color: Tokens.ink,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Version $kAppVersion',
                    key: const ValueKey('about-version'),
                    style: _body(),
                  ),
                ],
              ),
            ),
          ],
        ),
        const PebbleSectionHeader(
          'How it works',
          padding: EdgeInsets.fromLTRB(4, 22, 4, 10),
        ),
        const _Step(
          emoji: '📷',
          tint: Tokens.useTint,
          ink: Tokens.useInk,
          title: 'Scan it',
          text: "Point at something you're about to throw out.",
        ),
        const SizedBox(height: 10),
        const _Step(
          emoji: '💡',
          tint: Tokens.giveTint,
          ink: Tokens.giveInk,
          title: 'Get one answer',
          text: 'Use it, give it, or toss it right, from a curated rules list.',
        ),
        const SizedBox(height: 10),
        const _Step(
          emoji: '✅',
          tint: Tokens.tossTint,
          ink: Tokens.tossInk,
          title: 'Do it',
          text: 'Find a drop-off or neighbour nearby, then watch your impact grow.',
        ),
        const PebbleSectionHeader(
          'Where the data comes from',
          padding: EdgeInsets.fromLTRB(4, 24, 4, 10),
        ),
        PebbleCard(
          radius: Tokens.rCard,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Disposal advice comes from a curated list written from official '
                'Boston-area pages. The photo is only used to pick a '
                'category.',
                style: _body(),
              ),
              const SizedBox(height: 10),
              Text(kOsmAttribution, style: _body()),
            ],
          ),
        ),
        const SizedBox(height: 12),
        PebbleNavTile(
          key: kAboutLicencesKey,
          title: 'Licences and credits',
          subtitle: 'Open-source software and fonts',
          leading: const PebbleLeading(
            icon: Icons.description_outlined,
            tint: Tokens.giveTint,
            ink: Tokens.giveInk,
          ),
          onTap: () => showLicences(context),
        ),
        const PebbleSectionHeader(
          'Privacy in short',
          padding: EdgeInsets.fromLTRB(4, 24, 4, 10),
        ),
        PebbleCard(
          color: Tokens.useTint,
          shadow: false,
          radius: Tokens.rCard,
          padding: const EdgeInsets.all(16),
          child: Text(
            'No account. Scan photos have their location data removed before '
            'they leave your phone, and are not stored. Your impact log stays '
            'on this device. Finding drop-offs sends your approximate '
            'location (rounded to about 100 m) to OpenStreetMap.',
            style: _body().copyWith(color: Tokens.useInk),
          ),
        ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.emoji,
    required this.tint,
    required this.ink,
    required this.title,
    required this.text,
  });

  final String emoji;
  final Color tint;
  final Color ink;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PebbleLeading(emoji: emoji, tint: tint, ink: ink),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                  height: 1.25,
                  color: Tokens.ink,
                ),
              ),
              Text(text, style: _body()),
            ],
          ),
        ),
      ],
    );
  }
}
