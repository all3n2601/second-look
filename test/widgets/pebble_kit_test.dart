import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/theme/app_theme.dart';
import 'package:second_look/theme/tokens.dart';
import 'package:second_look/widgets/widgets.dart';

import '../support/load_fonts.dart';

Widget _host(Widget child, {double textScale = 1}) => MaterialApp(
  theme: buildTheme(),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Scaffold(body: SafeArea(child: child)),
  ),
);

void main() {
  setUpAll(loadAppFonts);

  Future<void> small(WidgetTester t) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  testWidgets('PebbleButton fires, disables and shows loading', (t) async {
    var taps = 0;
    await t.pumpWidget(
      _host(PebbleButton(label: 'I used it', onPressed: () => taps++)),
    );
    await t.tap(find.text('I used it'));
    expect(taps, 1);

    await t.pumpWidget(
      _host(const PebbleButton(label: 'Off', onPressed: null)),
    );
    await t.tap(find.text('Off'));
    expect(taps, 1);

    await t.pumpWidget(
      _host(
        PebbleButton(label: 'Busy', onPressed: () => taps++, loading: true),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await t.tap(find.byType(PebbleButton));
    expect(taps, 1);
  });

  testWidgets('PebbleButton is at least 44pt tall in every style', (t) async {
    for (final s in PebbleButtonStyle.values) {
      await t.pumpWidget(
        _host(
          PebbleButton(
            label: 'Go',
            onPressed: () {},
            style: s,
            tier: Tier.give,
          ),
        ),
      );
      expect(
        t.getSize(find.byType(PebbleButton)).height,
        greaterThanOrEqualTo(44),
      );
    }
  });

  testWidgets('amber filled button uses dark text, not white', (t) async {
    await t.pumpWidget(
      _host(PebbleButton(label: 'Take it', onPressed: () {}, tier: Tier.toss)),
    );
    final text = t.widget<Text>(find.text('Take it'));
    expect(text.style!.color, Tokens.onToss);
  });

  testWidgets('long labels and 1.3x text do not overflow at 320x568', (
    t,
  ) async {
    await small(t);
    await t.pumpWidget(
      _host(
        SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              PebbleButton(
                label: 'I dropped it off at the recycling centre',
                onPressed: () {},
              ),
              const SizedBox(height: 8),
              PebbleSwitchTile(
                title: 'Identify items with AI',
                subtitle: 'Sends a small photo to be identified. Turn off to pick from a list instead.',
                value: true,
                onChanged: (_) {},
                leading: const PebbleLeading(emoji: '✨'),
              ),
              const SizedBox(height: 8),
              PebbleChoiceTile<int>(
                title: 'Search radius',
                subtitle: 'How far to look for drop-offs and swaps',
                options: const [
                  PebbleOption(value: 1, label: '1 mi'),
                  PebbleOption(value: 2, label: '3 mi'),
                  PebbleOption(value: 3, label: '6 mi'),
                  PebbleOption(value: 4, label: '16 mi'),
                ],
                value: 3,
                onChanged: (_) {},
              ),
              const SizedBox(height: 8),
              PebbleNavTile(
                title: 'About and licences',
                trailingText: 'v1.0.0',
                onTap: () {},
              ),
            ],
          ),
        ),
        textScale: 1.3,
      ),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('PebbleSwitchTile toggles from the card and the switch', (
    t,
  ) async {
    var v = false;
    await t.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (_, set) => PebbleSwitchTile(
            title: 'Haptics',
            value: v,
            onChanged: (x) => set(() => v = x),
          ),
        ),
      ),
    );
    await t.tap(find.text('Haptics'));
    await t.pump();
    expect(v, isTrue);
    await t.tap(find.byType(Switch));
    await t.pump();
    expect(v, isFalse);
  });

  testWidgets('PebbleSwitchTile exposes toggled semantics', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(
      _host(
        PebbleSwitchTile(
          title: 'Haptics',
          subtitle: 'Buzz on tap',
          value: true,
          onChanged: (_) {},
        ),
      ),
    );
    expect(
      t.getSemantics(find.bySemanticsLabel('Haptics. Buzz on tap')),
      matchesSemantics(
        label: 'Haptics. Buzz on tap',
        hasToggledState: true,
        isToggled: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    h.dispose();
  });

  testWidgets('PebbleSegmented selects and reports', (t) async {
    int? picked;
    await t.pumpWidget(
      _host(
        PebbleSegmented<int>(
          options: const [
            PebbleOption(value: 1, label: 'Small'),
            PebbleOption(value: 2, label: 'Normal'),
            PebbleOption(value: 3, label: 'Large'),
          ],
          value: 2,
          onChanged: (v) => picked = v,
        ),
      ),
    );
    await t.tap(find.text('Large'));
    expect(picked, 3);
  });

  testWidgets('PebbleNavTile taps and marks destructive', (t) async {
    var n = 0;
    await t.pumpWidget(
      _host(
        PebbleNavTile(
          title: 'Delete my data',
          destructive: true,
          onTap: () => n++,
        ),
      ),
    );
    await t.tap(find.text('Delete my data'));
    expect(n, 1);
    expect(
      t.widget<Text>(find.text('Delete my data')).style!.color,
      Tokens.error,
    );
  });

  testWidgets('Medallion shows emoji, and tier variant tints it', (t) async {
    await t.pumpWidget(_host(Medallion.tier(tier: Tier.use, emoji: '🍎')));
    expect(find.text('🍎'), findsOneWidget);
    final box = t.widget<Container>(
      find
          .descendant(
            of: find.byType(Medallion),
            matching: find.byType(Container),
          )
          .first,
    );
    expect((box.decoration as BoxDecoration).color, Tokens.useTint);
  });

  testWidgets('PebbleFloatingTabBar reports taps and marks selection', (
    t,
  ) async {
    var idx = 0;
    await t.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (_, set) => PebbleFloatingTabBar(
            currentIndex: idx,
            onTap: (i) => set(() => idx = i),
            items: const [
              PebbleTabItem(label: 'Scan', icon: Icons.photo_camera_outlined),
              PebbleTabItem(label: 'My impact', icon: Icons.eco_outlined),
            ],
          ),
        ),
      ),
    );
    await t.tap(find.text('My impact'));
    await t.pump();
    expect(idx, 1);
  });

  testWidgets('PebbleChip is static unless tappable', (t) async {
    var n = 0;
    await t.pumpWidget(
      _host(
        Column(
          children: [
            const PebbleChip(label: "We're pretty sure"),
            PebbleChip(label: 'Filter', selected: true, onTap: () => n++),
          ],
        ),
      ),
    );
    await t.tap(find.text('Filter'));
    expect(n, 1);
  });

  testWidgets('PebbleScaffold shows title, back and pinned bottom', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: PebbleScaffold(
          title: 'Settings',
          showBack: true,
          body: const Text('body'),
          bottom: PebbleButton(label: 'Done', onPressed: () {}),
        ),
      ),
    );
    expect(find.text('Settings'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('body'), findsOneWidget);
  });

  testWidgets('showPebbleSheet presents content and dismisses', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPebbleSheet<void>(
              context,
              title: 'Pick one',
              builder: (_) => const Text('sheet body'),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Pick one'), findsOneWidget);
    expect(find.text('sheet body'), findsOneWidget);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(find.text('sheet body'), findsNothing);
  });

  testWidgets(
    'AnimatedCount counts up, or shows the value at once when motion is reduced',
    (t) async {
      await t.pumpWidget(_host(const AnimatedCount(value: 12)));
      expect(find.text('12'), findsNothing);
      await t.pumpAndSettle();
      expect(find.text('12'), findsOneWidget);

      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: const AnimatedCount(value: 7),
          ),
        ),
      );
      expect(find.text('7'), findsOneWidget);
    },
  );

  testWidgets('PebbleRing and progress bar render, including empty', (t) async {
    await t.pumpWidget(
      _host(
        const Column(
          children: [
            PebbleRing(
              segments: [
                PebbleRingSegment(2, Tokens.use),
                PebbleRingSegment(1, Tokens.give),
                PebbleRingSegment(1, Tokens.toss),
              ],
              child: Text('4'),
            ),
            PebbleRing(segments: [], size: 80, thickness: 10),
            PebbleProgressBar(value: 0.5),
            PebbleProgressBar(value: 3),
            PebbleProgressBar(value: double.nan),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('4'), findsOneWidget);
  });

  testWidgets('DaysBar fills min(days, 5) segments', (t) async {
    await t.pumpWidget(_host(const DaysBar(daysLeft: 3, color: Tokens.use)));
    expect(find.byKey(const ValueKey('days-seg')), findsNWidgets(5));
    expect(find.byKey(const ValueKey('days-seg-on')), findsNWidgets(3));
    await t.pumpWidget(_host(const DaysBar(daysLeft: 99, color: Tokens.use)));
    expect(find.byKey(const ValueKey('days-seg-on')), findsNWidgets(5));
  });

  testWidgets('PebbleNotice variants render text', (t) async {
    await t.pumpWidget(
      _host(
        const Column(
          children: [
            PebbleNotice(text: 'Heads up', emoji: '⚠️'),
            PebbleNotice.error(text: 'Could not load'),
            PebbleNotice.tip(text: 'Good to know'),
          ],
        ),
      ),
    );
    expect(find.text('Heads up'), findsOneWidget);
    expect(find.text('Could not load'), findsOneWidget);
    expect(find.text('Good to know'), findsOneWidget);
  });
}
