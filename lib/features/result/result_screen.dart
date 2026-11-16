import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/decision_engine.dart';
import '../../core/models.dart';
import '../../data/scan_api.dart';
import '../../providers.dart';
import '../../theme/tokens.dart';
import '../../widgets/days_bar.dart';
import '../../widgets/stamp_badge.dart';
import '../shared/kind_icon.dart';
import 'result_args.dart';

class ResultScreen extends ConsumerWidget {
  const ResultScreen({super.key, required this.args});

  final ResultArgs args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scan = args.scan;
    Widget body;
    if (scan == null) {
      body = _NoScan(failure: args.failure);
    } else {
      final rules = ref.watch(ruleBookProvider);
      body = rules.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        // Without rules nothing can be recommended: same as no usable scan.
        error: (_, _) => const _NoScan(failure: ScanFailure.unrecognized),
        data: (book) {
          final options = decide(scan, book.byId(scan.categoryId));
          if (options.isEmpty) {
            return const _NoScan(failure: ScanFailure.unrecognized);
          }
          return _Options(scan: scan, options: options);
        },
      );
    }

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const _AppBar(),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

class _AppBar extends StatelessWidget {
  const _AppBar();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/scan'),
          ),
          const SizedBox(width: 2),
          Text('Result', style: Theme.of(context).textTheme.titleMedium),
        ],
      ),
    );
  }
}

void _open(BuildContext context, ActionOption option, ScanResult scan) {
  switch (option.tier) {
    case Tier.toss:
      context.push('/toss?rule=${Uri.encodeQueryComponent(scan.categoryId)}');
    case Tier.give:
      context.push('/give', extra: scan);
    case Tier.use:
      context.push('/use', extra: scan);
  }
}

class _Options extends StatelessWidget {
  const _Options({required this.scan, required this.options});

  final ScanResult scan;
  final List<ActionOption> options;

  @override
  Widget build(BuildContext context) {
    final hazardous = scan.kind == ItemKind.hazardous;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
      children: [
        _ItemTag(scan: scan),
        const SizedBox(height: 14),
        _TallBlock(
          option: options.first,
          hazardous: hazardous,
          daysLeft: scan.kind == ItemKind.food && options.first.tier == Tier.use
              ? scan.daysLeft
              : null,
          onTap: () => _open(context, options.first, scan),
        ),
        const SizedBox(height: 14),
        for (var i = 1; i < options.length; i++) ...[
          if (i > 1) const SizedBox(height: 8),
          _SlimRow(
            key: ValueKey('result-row-$i'),
            option: options[i],
            onTap: () => _open(context, options[i], scan),
          ),
        ],
        if (hazardous) const _HazardNote(),
      ],
    );
  }
}

/// Item tag: notched left edge and a punched hole, as in the design.
class _ItemTag extends StatelessWidget {
  const _ItemTag({required this.scan});

  final ScanResult scan;

  @override
  Widget build(BuildContext context) {
    final pct = (scan.confidence * 100).round();
    return ClipPath(
      clipper: const _TagClipper(),
      child: Container(
        color: Tokens.card,
        padding: const EdgeInsets.fromLTRB(46, 12, 14, 12),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: Tokens.paper2,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Icon(kindIcon(scan.kind), size: 34, color: Tokens.ink),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    scan.itemName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: Tokens.bodyFont,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                      color: Tokens.ink,
                    ),
                  ),
                  Text(
                    '$pct% sure',
                    style: const TextStyle(
                      fontFamily: Tokens.bodyFont,
                      fontSize: 13,
                      color: Tokens.ink2,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TagClipper extends CustomClipper<Path> {
  const _TagClipper();

  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, size.height / 2)
    ..lineTo(16, 0)
    ..lineTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(16, size.height)
    ..close();

  @override
  bool shouldReclip(_TagClipper old) => false;
}

String _whereLabel(Tier tier) => switch (tier) {
      Tier.use => 'See how',
      Tier.give => 'Give it away',
      Tier.toss => 'See drop-offs',
    };

class _TallBlock extends StatelessWidget {
  const _TallBlock({
    required this.option,
    required this.hazardous,
    required this.onTap,
    this.daysLeft,
  });

  final ActionOption option;
  final bool hazardous;

  /// Time left for fresh food on the USE block; draws the days bar.
  final int? daysLeft;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = Tokens.onTier(option.tier);
    return Semantics(
      button: true,
      label: '${option.title}. ${option.subtitle}',
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('result-block'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 262),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Tokens.tierColor(option.tier),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Stack(
              children: [
                if (hazardous)
                  const Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 12,
                    child: _HazardStripe(),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(30, 20, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Align(
                        alignment: Alignment.topRight,
                        child: StampBadge(tier: option.tier, color: fg),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        option.title,
                        style: TextStyle(
                          fontFamily: Tokens.bodyFont,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                          color: fg,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        option.subtitle,
                        key: const ValueKey('option-subtitle'),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: Tokens.bodyFont,
                          fontSize: 15,
                          height: 1.45,
                          color: fg,
                        ),
                      ),
                      if (daysLeft != null) ...[
                        const SizedBox(height: 14),
                        DaysBar(daysLeft: daysLeft!, color: fg),
                      ],
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              _whereLabel(option.tier),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: Tokens.bodyFont,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: fg,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.chevron_right, size: 18, color: fg),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ink and amber diagonal stripes down the left edge of a hazard block.
class _HazardStripe extends StatelessWidget {
  const _HazardStripe();

  @override
  Widget build(BuildContext context) {
    return const ExcludeSemantics(
      child: ClipRRect(
        key: ValueKey('hazard-stripe'),
        borderRadius: BorderRadius.horizontal(left: Radius.circular(6)),
        child: CustomPaint(painter: _StripePainter()),
      ),
    );
  }
}

class _StripePainter extends CustomPainter {
  const _StripePainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Tokens.toss);
    final ink = Paint()..color = Tokens.ink;
    const period = 14.0 * 1.4142135623730951; // 14px along the stripe normal
    // -45deg stripes: ink band then amber band of equal width.
    for (var y = -size.width - period; y < size.height + period; y += period) {
      final path = Path()
        ..moveTo(0, y + size.width)
        ..lineTo(size.width, y)
        ..lineTo(size.width, y + period / 2)
        ..lineTo(0, y + size.width + period / 2)
        ..close();
      canvas.drawPath(path, ink);
    }
  }

  @override
  bool shouldRepaint(_StripePainter old) => false;
}

class _SlimRow extends StatelessWidget {
  const _SlimRow({super.key, required this.option, required this.onTap});

  final ActionOption option;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${option.title}. ${option.subtitle}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
          decoration: BoxDecoration(
            color: Tokens.card,
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(4),
            ),
            border: Border(
              left: BorderSide(color: Tokens.tierColor(option.tier), width: 6),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      option.title,
                      style: const TextStyle(
                        fontFamily: Tokens.bodyFont,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Tokens.ink,
                      ),
                    ),
                    Text(
                      option.subtitle,
                      key: const ValueKey('option-subtitle'),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: Tokens.bodyFont,
                        fontSize: 13,
                        color: Tokens.ink2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const Icon(Icons.chevron_right, size: 18, color: Tokens.ink2),
            ],
          ),
        ),
      ),
    );
  }
}

class _HazardNote extends StatelessWidget {
  const _HazardNote();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Tokens.paper2,
          borderRadius: BorderRadius.circular(4),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(Icons.info_outline, size: 18, color: Tokens.ink),
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                "Use and Give aren't offered for hazardous items.",
                style: TextStyle(
                  fontFamily: Tokens.bodyFont,
                  fontSize: 14,
                  color: Tokens.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _failureMessage(ScanFailure? failure) => switch (failure) {
      ScanFailure.offline =>
        "You're offline, so we couldn't identify that. Pick what it is from "
            'the list instead.',
      ScanFailure.timeout =>
        'That took too long. Try again, or pick what it is from the list.',
      ScanFailure.unrecognized || null =>
        "We couldn't tell what that is. Pick what it is from the list.",
    };

/// No usable scan. Task 13 replaces the placeholder with the category picker.
class _NoScan extends StatelessWidget {
  const _NoScan({required this.failure});

  final ScanFailure? failure;

  @override
  Widget build(BuildContext context) {
    // A bare "Pick from list" (no scan, no failure) needs no apology.
    final message = failure == null
        ? 'Choose what it is from the list.'
        : _failureMessage(failure);
    return ListView(
      key: const ValueKey('result-no-scan'),
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
      children: [
        Text(message, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 14),
        Container(
          key: const ValueKey('picker-placeholder'),
          height: 140,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Tokens.ink2, width: 2),
          ),
          child: const Text(
            'Category list coming soon',
            style: TextStyle(
              fontFamily: Tokens.bodyFont,
              fontSize: 14,
              color: Tokens.ink2,
            ),
          ),
        ),
      ],
    );
  }
}
