import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Matches `version:` in pubspec.yaml (a test keeps the two equal).
const String kAppVersion = '1.0.0+1';

/// Required credit for OpenStreetMap data (drop-offs, pantries, map tiles).
const String kOsmAttribution =
    'Map data © OpenStreetMap contributors (ODbL, openstreetmap.org/copyright).';

const _fontLicenses = {
  'Big Shoulders Display': 'assets/fonts/OFL-BigShouldersDisplay.txt',
  'Public Sans': 'assets/fonts/OFL-PublicSans.txt',
};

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

/// Flutter's standard license page, headed with the app name, version and
/// the OpenStreetMap credit.
void showAbout(BuildContext context) {
  showLicensePage(
    context: context,
    applicationName: 'Second Look',
    applicationVersion: kAppVersion,
    applicationLegalese: kOsmAttribution,
  );
}
