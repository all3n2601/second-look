import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../data/diversion_repo.dart';
import '../../providers.dart';
import '../about/about.dart';
import '../../theme/tokens.dart';
import '../../widgets/stamp_badge.dart';

/// Most stamps drawn on the sheet; the rest are summarised as "+N more".
const int kMaxStamps = 60;

/// Narrowest a tier segment of the bar gets, so a small count stays legible.
const double _minSegmentWidth = 56;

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
  return oneDecimal >= 10 ? kg.round().toString() : oneDecimal.toStringAsFixed(1);
}

String _tierLabel(Tier t) => switch (t) {
  Tier.use => 'Use',
  Tier.give => 'Give',
  Tier.toss => 'Toss',
};

String _semanticSummary(DiversionSummary s) {
  final metric = impactMetricLine(s);
  return 'Impact. ${s.total} items diverted: '
      '${s.itemsByTier[Tier.use]} use, ${s.itemsByTier[Tier.give]} give, '
      '${s.itemsByTier[Tier.toss]} toss. '
      '${formatKg(s.kg)} kilograms kept out of the trash. '
      '${formatCo2e(s.co2eKg)} kilograms of CO2e avoided, an estimate.'
      '${metric == null ? '' : ' $metric.'}';
}

class ImpactScreen extends ConsumerWidget {
  const ImpactScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(diversionSummaryProvider);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                key: const ValueKey('about-button'),
                tooltip: 'About, licenses and map credits',
                icon: const Icon(Icons.info_outline),
                color: Tokens.ink2,
                onPressed: () => showAbout(context),
              ),
            ),
            Expanded(
              child: summary.when(
                // Keep showing the old numbers while a refresh is in flight.
                skipLoadingOnReload: true,
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => _ErrorView(
                  onRetry: () => ref.invalidate(diversionSummaryProvider),
                ),
                data: (s) => s.total == 0 ? const _EmptyView() : _FilledView(s),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Couldn't load your impact",
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: onRetry,
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyView extends StatelessWidget {
  const _EmptyView();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.insights_outlined, size: 48, color: Tokens.ink2),
            const SizedBox(height: 12),
            Text(
              'Nothing yet',
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              "Scan something you're about to throw out.",
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: () => context.go('/scan'),
              child: const Text('Scan item'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilledView extends StatelessWidget {
  const _FilledView(this.summary);

  final DiversionSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metric = impactMetricLine(summary);
    final showMeter =
        metric != null &&
        summary.hazardousScanned >= summary.hazardousSentToDropOff;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: _semanticSummary(summary),
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${summary.total}',
                      key: const ValueKey('impact-total'),
                      style: const TextStyle(
                        fontFamily: Tokens.displayFont,
                        fontSize: 104,
                        fontWeight: FontWeight.w900,
                        fontVariations: [FontVariation('wght', 900)],
                        height: 0.85,
                        letterSpacing: 1,
                        color: Tokens.ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text('items diverted', style: theme.textTheme.titleSmall),
                const SizedBox(height: 12),
                _TierBar(summary.itemsByTier),
                const SizedBox(height: 12),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _StatTile(
                          key: const ValueKey('impact-kg'),
                          value: '${formatKg(summary.kg)} kg',
                          label: 'kept out of the trash',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _StatTile(
                          key: const ValueKey('impact-co2e'),
                          value: '${formatCo2e(summary.co2eKg)} kg',
                          label: 'CO₂e avoided (estimate)',
                        ),
                      ),
                    ],
                  ),
                ),
                if (metric != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    metric,
                    key: const ValueKey('impact-metric'),
                    style: theme.textTheme.titleSmall,
                  ),
                  if (showMeter) ...[
                    const SizedBox(height: 8),
                    _Meter(
                      fraction:
                          summary.hazardousSentToDropOff /
                          summary.hazardousScanned,
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          _StampSheet(summary.history),
        ],
      ),
    );
  }
}

class _TierBar extends StatelessWidget {
  const _TierBar(this.counts);

  final Map<Tier, int> counts;

  @override
  Widget build(BuildContext context) {
    // Zero tiers are hidden; the rest share the width in proportion to their
    // counts, each guaranteed a minimum so small counts stay visible.
    final shown = [
      for (final t in Tier.values)
        if ((counts[t] ?? 0) > 0) t,
    ];
    final total = shown.fold<int>(0, (a, t) => a + counts[t]!);
    const gap = 4.0;
    // Grows with the text scale so larger text does not overflow the segments.
    final height = math.max(58.0, MediaQuery.textScalerOf(context).scale(58));
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, box) {
          final free = math.max(
            0.0,
            box.maxWidth -
                (shown.length - 1) * gap -
                shown.length * _minSegmentWidth,
          );
          return Row(
            key: const ValueKey('impact-tierbar'),
            children: [
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0) const SizedBox(width: gap),
                SizedBox(
                  key: ValueKey('tier-${shown[i].name}'),
                  width: _minSegmentWidth + free * counts[shown[i]]! / total,
                  child: _Segment(tier: shown[i], count: counts[shown[i]]!),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.tier, required this.count});

  final Tier tier;
  final int count;

  @override
  Widget build(BuildContext context) {
    final fg = Tokens.onTier(tier);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Tokens.tierColor(tier),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _tierLabel(tier),
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(
                fontFamily: Tokens.bodyFont,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1.1,
                color: fg,
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontFamily: Tokens.displayFont,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    fontVariations: const [FontVariation('wght', 900)],
                    height: 1,
                    color: fg,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({super.key, required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Tokens.card,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: const TextStyle(
                  fontFamily: Tokens.displayFont,
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                  fontVariations: [FontVariation('wght', 900)],
                  height: 1,
                  color: Tokens.ink,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _Meter extends StatelessWidget {
  const _Meter({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        key: const ValueKey('impact-meter'),
        height: 10,
        child: ColoredBox(
          color: Tokens.paper2,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: fraction.clamp(0.0, 1.0),
              heightFactor: 1,
              child: const ColoredBox(color: Tokens.toss),
            ),
          ),
        ),
      ),
    );
  }
}

/// One small stamp per diverted item, oldest first so the newest lands last.
/// Past [kMaxStamps] only the newest are drawn, with a "+N more" note.
class _StampSheet extends StatelessWidget {
  const _StampSheet(this.history);

  final List<Tier> history;

  @override
  Widget build(BuildContext context) {
    final hidden = math.max(0, history.length - kMaxStamps);
    final visible = history.sublist(hidden);
    // Purely decorative: the screen's semantic summary already counts items.
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            key: const ValueKey('impact-stamps'),
            spacing: 6,
            runSpacing: 8,
            children: [
              for (final tier in visible)
                StampBadge(tier: tier, size: StampSize.tiny, animate: false),
            ],
          ),
          if (hidden > 0) ...[
            const SizedBox(height: 8),
            Text(
              '+$hidden more',
              key: const ValueKey('impact-stamps-more'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}
