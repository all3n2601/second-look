import 'dart:io';

import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/features/about/about.dart';
import 'package:second_look/features/impact/impact_screen.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/theme/app_theme.dart';

import '../support/load_fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  test('both font OFL texts are declared as assets and readable', () async {
    for (final f in ['OFL-BigShouldersDisplay.txt', 'OFL-PublicSans.txt']) {
      final text = await rootBundle.loadString('assets/fonts/$f');
      expect(text, contains('SIL OPEN FONT LICENSE'), reason: f);
    }
  });

  test('registerFontLicenses adds both fonts to the license registry',
      () async {
    LicenseRegistry.reset();
    registerFontLicenses(rootBundle);
    final entries = await LicenseRegistry.licenses.toList();
    final byPackage = {
      for (final e in entries)
        for (final p in e.packages) p: e,
    };
    expect(byPackage.keys,
        containsAll(['Big Shoulders Display', 'Public Sans']));
    for (final p in ['Big Shoulders Display', 'Public Sans']) {
      final text =
          byPackage[p]!.paragraphs.map((x) => x.text).join('\n');
      expect(text, contains('SIL OPEN FONT LICENSE'), reason: p);
      expect(text, contains('Copyright'), reason: p);
    }
  });

  test('kAppVersion matches pubspec.yaml', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    expect(kAppVersion, line.substring('version:'.length).trim());
  });

  testWidgets('Impact screen About entry shows version, OSM credit and the '
      'font licenses', (tester) async {
    LicenseRegistry.reset();
    registerFontLicenses(rootBundle);
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          diversionSummaryProvider.overrideWith(
            (ref) async => const DiversionSummary.empty(),
          ),
        ],
        child: MaterialApp(theme: buildTheme(), home: const ImpactScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // The license page loads its entries with real async asset reads, which
    // FakeAsync does not advance: give them real time between pumps.
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      }
      await tester.pump(const Duration(milliseconds: 500));
    }

    await tester.tap(find.byKey(const ValueKey('about-button')));
    await settle();
    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text('Second Look'), findsWidgets);
    expect(find.text(kAppVersion), findsOneWidget);
    expect(find.textContaining('Map data © OpenStreetMap contributors'),
        findsOneWidget);

    expect(find.text('Big Shoulders Display'), findsOneWidget);
    expect(find.text('Public Sans'), findsOneWidget);
  });
}
