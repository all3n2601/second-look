import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/units.dart';
import '../../data/diversion_repo.dart';
import '../../data/settings_repo.dart';
import '../../providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/widgets.dart';
import '../about/about.dart';

/// The success-metric line, or null when no hazardous item went to a drop-off.
///
/// Manual-picker items are not scans, so when more hazardous items were sent
/// than scanned the "of Y scanned" form would be wrong and the plain count is
/// used instead.
String? impactMetricLine(DiversionSummary s) {
  final sent = s.hazardousSentToDropOff;
  if (sent <= 0) return null;
  if (s.hazardousScanned >= sent) {
    return '$sent of ${s.hazardousScanned} hazardous items scanned went to a '
        'drop-off';
  }
  return sent == 1
      ? '1 hazardous item sent to a drop-off'
      : '$sent hazardous items sent to a drop-off';
}

/// Small non-zero amounts never read as "0.0": two decimals below 0.1, and
/// "<0.01" below that.
String _tiny(double v) => v < 0.01 ? '<0.01' : v.toStringAsFixed(2);

String formatKg(double kg) {
  if (kg > 0 && kg < 0.1) return _tiny(kg);
  return kg.toStringAsFixed(1);
}

/// CO2e is an estimate: whole numbers from 10 up, one decimal below. The
/// value is rounded first and the format chosen from the rounded value, so
/// 9.96 reads "10", not "10.0".
String formatCo2e(double kg) {
  if (kg > 0 && kg < 0.1) return _tiny(kg);
  final oneDecimal = double.parse(kg.toStringAsFixed(1));
  return oneDecimal >= 10
      ? kg.round().toString()
      : oneDecimal.toStringAsFixed(1);
}

/// A weight in the user's unit. [formatWeight] rounds to one decimal, which
/// would show a small non-zero amount as "0.0", so values under 0.1 keep two
/// decimals (or read "<0.01") like [formatKg].
String formatImpactWeight(double kg, DistanceUnit units) {
  final unit = units == DistanceUnit.imperial ? 'lb' : 'kg';
  final shown = units == DistanceUnit.imperial ? kg * 2.2046226218 : kg;
  if (shown > 0 && shown < 0.1) return '${_tiny(shown)} $unit';
  return formatWeight(kg, units);
}

String _tierLabel(Tier t) => switch (t) {
  Tier.use => 'Used',
  Tier.give => 'Given',
  Tier.toss => 'Tossed right',
};

String _tierEmoji(Tier t) => switch (t) {
  Tier.use => '🥗',
  Tier.give => '🎁',
  Tier.toss => '♻️',
};

String headlineFor(int total) =>
    'You kept $total ${total == 1 ? 'thing' : 'things'} out of the trash';

String _semanticSummary(DiversionSummary s, DistanceUnit units, bool showCo2) {
  final metric = impactMetricLine(s);
  return 'Impact. ${s.total} items diverted: '
      '${s.itemsByTier[Tier.use]} used, ${s.itemsByTier[Tier.give]} given, '
      '${s.itemsByTier[Tier.toss]} tossed right. '
      '${formatImpactWeight(s.kg, units)} kept out of the trash. '
      '${showCo2 ? '${formatImpactWeight(s.co2eKg, units)} of CO2e avoided, an estimate.' : ''}'
      '${metric == null ? '' : ' $metric.'}';
}

class ImpactScreen extends ConsumerWidget {
  const ImpactScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(diversionSummaryProvider);
    final units = ref.watch(settingsProvider.select((s) => s.units));
    final showCo2 = ref.watch(settingsProvider.select((s) => s.showCo2));
    return PebbleScaffold(
      scroll: false,
      padding: EdgeInsets.zero,
      actions: [
        PebbleIconButton(
          key: const ValueKey('about-button'),
          icon: Icons.info_outline_rounded,
          semanticLabel: 'About, licences and map credits',
          onPressed: () => showAbout(context),
        ),
        const PebbleGearButton(),
      ],
      body: summary.when(
        // Keep showing the old numbers while a refresh is in flight.
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) =>
            _ErrorView(onRetry: () => ref.invalidate(diversionSummaryProvider)),
        data: (s) => s.total == 0
            ? const _EmptyView()
            : _FilledView(s, units: units, showCo2: showCo2),
      ),
    );
  }
}

/// Scrolling page body that clears the floating tab bar.
class _Page extends StatelessWidget {
  const _Page({required this.children, this.center = false});

  final List<Widget> children;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final bottom = 28 + MediaQuery.paddingOf(context).bottom;
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(Tokens.pagePad, 8, Tokens.pagePad, bottom),
        child: center
            ? ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(0, box.maxHeight - 8 - bottom),
                ),
                child: Center(child: column),
              )
            : column,
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return _Page(
      center: true,
      children: [
        const Center(
          child: Medallion(
            emoji: '😕',
            size: 88,
            tint: Tokens.errorTint,
            shadowColor: Tokens.error,
          ),
        ),
        const SizedBox(height: 22),
        const _Title("Couldn't load your impact"),
        const SizedBox(height: 6),
        const _Lead('Check that the app has room to save, then try again.'),
        const SizedBox(height: 22),
        Center(
          child: PebbleButton(
            label: 'Try again',
            expand: false,
            style: PebbleButtonStyle.tonal,
            onPressed: onRetry,
          ),
        ),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text, {this.size = 27});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: Tokens.fontFamily,
        fontWeight: FontWeight.w900,
        fontSize: size,
        height: 1.15,
        color: Tokens.ink,
      ),
    ),
  );
}

class _Lead extends StatelessWidget {
  const _Lead(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.center,
    style: const TextStyle(
      fontFamily: Tokens.fontFamily,
      fontWeight: FontWeight.w700,
      fontSize: 16,
      height: 1.4,
      color: Tokens.muted,
    ),
  );
}

class _EmptyView extends StatelessWidget {
  const _EmptyView();

  @override
  Widget build(BuildContext context) {
    return _Page(
      center: true,
      children: [
        const Center(
          child: Medallion(
            key: ValueKey('impact-empty'),
            emoji: '🌱',
            size: 120,
            tint: Tokens.useTint,
            shadowColor: Tokens.use,
          ),
        ),
        const SizedBox(height: 28),
        const _Title('Nothing here yet', size: 30),
        const SizedBox(height: 8),
        const _Lead(
          "Scan something you're about to throw out. We'll tell you the best "
          'thing to do with it, and your impact grows here.',
        ),
        const SizedBox(height: 28),
        PebbleButton(
          label: 'Scan something',
          icon: Icons.photo_camera_rounded,
          onPressed: () => context.go('/scan'),
        ),
      ],
    );
  }
}

class _FilledView extends StatelessWidget {
  const _FilledView(this.summary, {required this.units, required this.showCo2});

  final DiversionSummary summary;
  final DistanceUnit units;
  final bool showCo2;

  @override
  Widget build(BuildContext context) {
    final metric = impactMetricLine(summary);
    final showMeter =
        metric != null &&
        summary.hazardousScanned >= summary.hazardousSentToDropOff;
    return _Page(
      children: [
        Semantics(
          container: true,
          label: _semanticSummary(summary, units, showCo2),
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                headlineFor(summary.total),
                key: const ValueKey('impact-headline'),
                style: const TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w900,
                  fontSize: 30,
                  height: 1.12,
                  color: Tokens.ink,
                ),
              ),
              const SizedBox(height: 18),
              _RingCard(summary),
              const SizedBox(height: 14),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final t in Tier.values) ...[
                      if (t != Tier.values.first) const SizedBox(width: 10),
                      Expanded(
                        child: _TierTile(
                          tier: t,
                          count: summary.itemsByTier[t] ?? 0,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _WeightCard(summary, units: units, showCo2: showCo2),
              if (metric != null) ...[
                const SizedBox(height: 14),
                _HazardCard(
                  metric: metric,
                  fraction: showMeter
                      ? summary.hazardousSentToDropOff /
                            summary.hazardousScanned
                      : null,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The total, counting up once, inside a ring in the three tier colours.
class _RingCard extends StatelessWidget {
  const _RingCard(this.summary);

  final DiversionSummary summary;

  @override
  Widget build(BuildContext context) {
    return PebbleCard(
      radius: Tokens.rHero,
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
      child: Center(
        child: PebbleRing(
          segments: [
            for (final t in Tier.values)
              PebbleRingSegment(
                (summary.itemsByTier[t] ?? 0).toDouble(),
                Tokens.tierColor(t),
              ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _TotalCount(summary.total),
              Text(
                summary.total == 1 ? 'thing' : 'things',
                style: const TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  height: 1.2,
                  color: Tokens.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A count-up like [AnimatedCount] but rendering a keyed [Text], so the total
/// can be found (and read) by `impact-total`.
class _TotalCount extends StatelessWidget {
  const _TotalCount(this.value);

  final int value;

  @override
  Widget build(BuildContext context) {
    final d = motionDuration(context, const Duration(milliseconds: 800));
    return TweenAnimationBuilder<double>(
      tween: Tween(
        begin: d == Duration.zero ? value.toDouble() : 0,
        end: value.toDouble(),
      ),
      duration: d,
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '${v.round()}',
          key: const ValueKey('impact-total'),
          style: const TextStyle(
            fontFamily: Tokens.fontFamily,
            fontWeight: FontWeight.w900,
            fontSize: 64,
            height: 1,
            color: Tokens.ink,
          ),
        ),
      ),
    );
  }
}

class _TierTile extends StatelessWidget {
  const _TierTile({required this.tier, required this.count});

  final Tier tier;
  final int count;

  @override
  Widget build(BuildContext context) {
    final ink = Tokens.tierInk(tier);
    return PebbleCard(
      key: ValueKey('tier-${tier.name}'),
      color: Tokens.tierTint(tier),
      radius: Tokens.rCard,
      shadow: false,
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            _tierEmoji(tier),
            style: const TextStyle(fontSize: 22, height: 1.1),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AnimatedCount(
              value: count,
              style: TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: FontWeight.w900,
                fontSize: 32,
                height: 1,
                color: ink,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _tierLabel(tier),
            style: TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w800,
              fontSize: 13.5,
              height: 1.2,
              color: ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _WeightCard extends StatelessWidget {
  const _WeightCard(this.summary, {required this.units, required this.showCo2});

  final DiversionSummary summary;
  final DistanceUnit units;
  final bool showCo2;

  @override
  Widget build(BuildContext context) {
    return PebbleCard(
      radius: Tokens.rCardLg,
      padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _Stat(
                key: const ValueKey('impact-kg'),
                emoji: '⚖️',
                value: formatImpactWeight(summary.kg, units),
                label: 'kept out of the trash',
              ),
            ),
            if (showCo2) ...[
              const SizedBox(width: 12),
              Expanded(
                child: _Stat(
                  key: const ValueKey('impact-co2e'),
                  emoji: '🌍',
                  value: formatImpactWeight(summary.co2eKg, units),
                  label: 'CO₂ saved (rough estimate)',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    super.key,
    required this.emoji,
    required this.value,
    required this.label,
  });

  final String emoji;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(emoji, style: const TextStyle(fontSize: 20, height: 1.1)),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: const TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w900,
              fontSize: 30,
              height: 1.1,
              color: Tokens.ink,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            fontFamily: Tokens.fontFamily,
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
            height: 1.3,
            color: Tokens.muted,
          ),
        ),
      ],
    );
  }
}

/// The hazardous success metric: calm, no celebration.
class _HazardCard extends StatelessWidget {
  const _HazardCard({required this.metric, required this.fraction});

  final String metric;

  /// Null when the "of Y" form does not apply, so no bar is drawn.
  final double? fraction;

  @override
  Widget build(BuildContext context) {
    return PebbleCard(
      radius: Tokens.rCardLg,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const PebbleLeading(
                emoji: '⚠️',
                tint: Tokens.tossTint,
                ink: Tokens.tossInk,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    metric,
                    key: const ValueKey('impact-metric'),
                    style: const TextStyle(
                      fontFamily: Tokens.fontFamily,
                      fontWeight: FontWeight.w800,
                      fontSize: 15.5,
                      height: 1.3,
                      color: Tokens.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (fraction != null) ...[
            const SizedBox(height: 14),
            PebbleProgressBar(
              key: const ValueKey('impact-meter'),
              value: fraction!,
              color: Tokens.toss,
              trackColor: Tokens.tossTint,
              height: 8,
            ),
          ],
        ],
      ),
    );
  }
}
