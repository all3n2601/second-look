import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/core/units.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/data/settings_repo.dart';
import 'package:second_look/features/settings/settings_screen.dart';
import 'package:second_look/providers.dart';
import 'package:second_look/theme/app_theme.dart';
import 'package:second_look/widgets/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/load_fonts.dart';

class _CountingScanCache extends InMemoryScanCache {
  int clears = 0;

  @override
  Future<void> clear() async {
    clears++;
    await super.clear();
  }
}

class _CountingDiversions extends InMemoryDiversionRepo {
  int clears = 0;

  @override
  Future<void> clearAll() async {
    clears++;
    await super.clearAll();
  }
}

class _Harness {
  _Harness(this.container, this.cache, this.diversions);

  final ProviderContainer container;
  final _CountingScanCache cache;
  final _CountingDiversions diversions;

  AppSettings get settings => container.read(settingsProvider);
}

Future<_Harness> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 2800),
  double textScale = 1.0,
  AppSettings initial = const AppSettings(),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final cache = _CountingScanCache();
  final diversions = _CountingDiversions();
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(initial),
      scanCacheProvider.overrideWithValue(cache),
      diversionRepoProvider.overrideWithValue(diversions),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const SettingsScreen(),
      ),
    ),
  );
  await tester.pump();
  return _Harness(container, cache, diversions);
}

Finder _tile(String title) => find.text(title);

void main() {
  setUpAll(loadAppFonts);

  testWidgets('renders every group and the main controls', (tester) async {
    await _pump(tester);
    for (final t in [
      'Settings',
      'Scanning',
      'Location & search',
      'Units',
      'Appearance & accessibility',
      'Content',
      'Privacy & data',
      'About',
      'Identify items with AI',
      'Save scan history',
      'Use my location',
      'Search radius',
      'Text size',
      'Reduce motion',
      'Haptics',
      'Show demo listings',
      'Extra safety reminders',
      'What leaves your phone',
      'Clear scan history',
      'Reset my impact',
      'Reset all settings',
      'About Second Look',
      'Open-source licences',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.textContaining('1024 px'), findsOneWidget);
    expect(find.textContaining('EXIF'), findsOneWidget);
    expect(find.textContaining('always shows'), findsOneWidget);
    expect(find.byKey(const ValueKey('text-size-preview')), findsOneWidget);
  });

  testWidgets('switches update the provider and persist to storage', (
    tester,
  ) async {
    final h = await _pump(tester);
    final cases = <String, bool Function(AppSettings)>{
      'Identify items with AI': (s) => s.identifyWithAi,
      'Save scan history': (s) => s.saveScanHistory,
      'Use my location': (s) => s.useLocation,
      'Haptics': (s) => s.haptics,
      'Show demo listings': (s) => s.showDemoListings,
      'Show CO\u2082 estimate': (s) => s.showCo2,
      'Extra safety reminders': (s) => s.showHazardNudges,
    };
    for (final e in cases.entries) {
      expect(e.value(h.settings), isTrue, reason: e.key);
      await tester.tap(_tile(e.key));
      await tester.pump();
      expect(e.value(h.settings), isFalse, reason: e.key);
      await tester.tap(_tile(e.key));
      await tester.pump();
      expect(e.value(h.settings), isTrue, reason: '${e.key} back on');
      await tester.tap(_tile(e.key));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 50));
    final stored = await SettingsRepo().load();
    expect(stored.identifyWithAi, isFalse);
    expect(stored.saveScanHistory, isFalse);
    expect(stored.useLocation, isFalse);
    expect(stored.haptics, isFalse);
    expect(stored.showDemoListings, isFalse);
    expect(stored.showCo2, isFalse);
    expect(stored.showHazardNudges, isFalse);
  });

  testWidgets('turning AI off explains that no photo leaves the phone', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.textContaining('AI is off'), findsNothing);
    await tester.tap(_tile('Identify items with AI'));
    await tester.pump();
    expect(find.textContaining('AI is off'), findsOneWidget);
  });

  testWidgets('radius chips read in the chosen unit and select', (
    tester,
  ) async {
    final h = await _pump(tester);
    for (final km in kSearchRadiiKm) {
      expect(
        find.text(formatRadius(km, DistanceUnit.imperial)),
        findsOneWidget,
      );
    }
    await tester.tap(find.text(formatRadius(25, DistanceUnit.imperial)));
    await tester.pump();
    expect(h.settings.searchRadiusKm, 25);

    await tester.tap(find.text('Metric'));
    await tester.pump();
    expect(h.settings.units, DistanceUnit.metric);
    expect(find.text('25 km'), findsOneWidget);
    expect(find.text('2 km'), findsOneWidget);
    expect(
      find.textContaining(formatDistance(1127, DistanceUnit.metric)),
      findsOneWidget,
    );

    await tester.tap(find.text('2 km'));
    await tester.pump();
    expect(h.settings.searchRadiusKm, 2);
    await tester.pump(const Duration(milliseconds: 50));
    expect((await SettingsRepo().load()).searchRadiusKm, 2);
  });

  testWidgets('text size and reduce motion choices apply', (tester) async {
    final h = await _pump(tester);
    await tester.tap(find.text('Large'));
    await tester.pump();
    expect(h.settings.textScale, TextScaleChoice.large);
    await tester.tap(find.text('Small'));
    await tester.pump();
    expect(h.settings.textScale, TextScaleChoice.small);

    await tester.tap(find.bySemanticsLabel('Reduce motion on'));
    await tester.pump();
    expect(h.settings.reduceMotion, ReduceMotion.on);
    await tester.tap(find.bySemanticsLabel('Reduce motion off'));
    await tester.pump();
    expect(h.settings.reduceMotion, ReduceMotion.off);
    await tester.tap(find.bySemanticsLabel('Follow system setting'));
    await tester.pump();
    expect(h.settings.reduceMotion, ReduceMotion.system);
  });

  testWidgets('clear scan history needs confirmation', (tester) async {
    final h = await _pump(tester);
    await tester.tap(_tile('Clear scan history'));
    await tester.pumpAndSettle();
    expect(find.text('Clear scan history?'), findsOneWidget);
    expect(h.cache.clears, 0);

    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(h.cache.clears, 0);
    expect(find.text('Scan history cleared.'), findsNothing);

    await tester.tap(_tile('Clear scan history'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear history'));
    await tester.pumpAndSettle();
    expect(h.cache.clears, 1);
    expect(h.diversions.clears, 0);
    expect(find.text('Scan history cleared.'), findsOneWidget);
  });

  testWidgets('reset my impact needs confirmation', (tester) async {
    final h = await _pump(tester);
    await tester.tap(_tile('Reset my impact'));
    await tester.pumpAndSettle();
    expect(find.text('Reset my impact?'), findsOneWidget);
    expect(find.textContaining('cannot be undone'), findsOneWidget);
    expect(h.diversions.clears, 0);

    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(h.diversions.clears, 0);

    await tester.tap(_tile('Reset my impact'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PebbleButton, 'Reset my impact'));
    await tester.pumpAndSettle();
    expect(h.diversions.clears, 1);
    expect(h.cache.clears, 0);
    expect(find.text('Your impact is back to zero.'), findsOneWidget);
  });

  testWidgets('reset all settings needs confirmation and restores defaults', (
    tester,
  ) async {
    final h = await _pump(
      tester,
      initial: const AppSettings(
        units: DistanceUnit.metric,
        searchRadiusKm: 25,
        haptics: false,
        identifyWithAi: false,
      ),
    );
    await tester.tap(_tile('Reset all settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(h.settings.units, DistanceUnit.metric);

    await tester.tap(_tile('Reset all settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset settings'));
    await tester.pumpAndSettle();
    expect(h.settings, const AppSettings());
    expect(find.text('Settings are back to the defaults.'), findsOneWidget);
  });

  testWidgets('about sheet shows the version and credit', (tester) async {
    await _pump(tester);
    await tester.tap(_tile('About Second Look'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Version '), findsOneWidget);
    expect(find.textContaining('OpenStreetMap'), findsOneWidget);
    expect(find.text('Open-source licences'), findsNWidgets(2));
  });

  for (final c in [(const Size(320, 568), 1.0), (const Size(320, 568), 1.3)]) {
    testWidgets('no overflow at ${c.$1.width}x${c.$1.height}, text x${c.$2}', (
      tester,
    ) async {
      final h = await _pump(tester, size: c.$1, textScale: c.$2);
      // Turn the conditional notice on and walk the whole page.
      await tester.tap(_tile('Identify items with AI'));
      await tester.pump();
      expect(h.settings.identifyWithAi, isFalse);
      final scroll = find.byType(Scrollable).first;
      await tester.drag(scroll, const Offset(0, -20000));
      await tester.pump();
      expect(find.text('Open-source licences'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('confirm sheets fit a small screen at large text', (
    tester,
  ) async {
    await _pump(tester, size: const Size(320, 568), textScale: 1.3);
    await tester.ensureVisible(_tile('Reset my impact'));
    await tester.pump();
    await tester.tap(_tile('Reset my impact'));
    await tester.pumpAndSettle();
    expect(find.text('Reset my impact?'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_tile('About Second Look'));
    await tester.pump();
    await tester.tap(_tile('About Second Look'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Version '), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
