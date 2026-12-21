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
import 'package:second_look/widgets/brand_mark.dart';
import 'package:second_look/widgets/pebble_sheet.dart';

import '../support/load_fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  test('the font OFL text is declared as an asset and readable', () async {
    for (final f in ['OFL-Nunito.txt']) {
      final text = await rootBundle.loadString('assets/fonts/$f');
      expect(text, contains('SIL OPEN FONT LICENSE'), reason: f);
    }
  });

  test('registerFontLicenses adds the font to the license registry', () async {
    LicenseRegistry.reset();
    registerFontLicenses(rootBundle);
    final entries = await LicenseRegistry.licenses.toList();
    final byPackage = {
      for (final e in entries)
        for (final p in e.packages) p: e,
    };
    expect(byPackage.keys, contains('Nunito'));
    for (final p in ['Nunito']) {
      final text = byPackage[p]!.paragraphs.map((x) => x.text).join('\n');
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

  Future<void> pumpImpact(
    WidgetTester tester, {
    double width = 390,
    double textScale = 1,
  }) async {
    LicenseRegistry.reset();
    registerFontLicenses(rootBundle);
    tester.view.physicalSize = Size(width * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          diversionSummaryProvider.overrideWith(
            (ref) async => const DiversionSummary.empty(),
          ),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const ImpactScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('About button opens a Pebble sheet with version, how it works, '
      'data sources, licences and privacy', (tester) async {
    await pumpImpact(tester);
    await tester.tap(find.byKey(const ValueKey('about-button')));
    await tester.pumpAndSettle();

    expect(find.byType(PebbleSheet), findsOneWidget);
    expect(find.byType(LicensePage), findsNothing);
    expect(find.text('Second Look'), findsOneWidget);
    expect(find.text('Version $kAppVersion'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(PebbleSheet),
        matching: find.byType(BrandLockup),
      ),
      findsOneWidget,
    );
    expect(find.text('Use it. Give it. Toss it right.'), findsOneWidget);
    expect(find.text('How it works'), findsOneWidget);
    for (final step in ['Scan it', 'Get one answer', 'Do it']) {
      expect(find.text(step), findsOneWidget, reason: step);
    }
    expect(find.text('Where the data comes from'), findsOneWidget);
    expect(find.text(kOsmAttribution), findsOneWidget);
    expect(find.byKey(kAboutLicencesKey), findsOneWidget);
    expect(find.text('Privacy in short'), findsOneWidget);
    expect(find.textContaining('No account'), findsOneWidget);
    expect(find.textContaining('about 100 m'), findsOneWidget);
  });

  testWidgets('About sheet does not overflow at 320 wide with large text', (
    tester,
  ) async {
    await pumpImpact(tester, width: 320, textScale: 1.5);
    await tester.tap(find.byKey(const ValueKey('about-button')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The sheet scrolls, so the last section is reachable.
    await tester.scrollUntilVisible(
      find.text('Privacy in short'),
      200,
      scrollable: find.descendant(
        of: find.byType(PebbleSheet),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Privacy in short'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Licences row opens the license page with version, OSM credit '
      'and the font licenses', (tester) async {
    await pumpImpact(tester);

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
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(kAboutLicencesKey));
    await settle();
    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text('Second Look'), findsWidgets);
    expect(find.text(kAppVersion), findsOneWidget);
    expect(
      find.textContaining('Map data © OpenStreetMap contributors'),
      findsOneWidget,
    );

    expect(find.text('Nunito'), findsOneWidget);
  });
}
