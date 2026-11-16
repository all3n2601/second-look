import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/decision_engine.dart';
import '../../core/disposal_rules.dart';
import '../../core/models.dart';
import '../../data/scan_api.dart';
import '../../providers.dart';
import '../../theme/tokens.dart';
import '../../widgets/days_bar.dart';
import '../../widgets/stamp_badge.dart';
import '../shared/kind_icon.dart';
import 'category_picker.dart';
import 'result_args.dart';

class ResultScreen extends ConsumerStatefulWidget {
  const ResultScreen({super.key, required this.args});

  final ResultArgs args;

  @override
  ConsumerState<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends ConsumerState<ResultScreen> {
  /// Set when the user picks a category by hand. Replaces the screen's content
  /// in place (no new route) so Back still returns to where we came from.
  ScanResult? _picked;

  @override
  Widget build(BuildContext context) {
    final scan = _picked ?? widget.args.scan;
    Widget body;
    if (scan == null) {
      body = _NoScan(failure: widget.args.failure, onPick: _onPick);
    } else {
      final rules = ref.watch(ruleBookProvider);
      body = rules.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        // Without rules nothing can be recommended: same as no usable scan.
        error: (_, _) =>
            _NoScan(failure: ScanFailure.unrecognized, onPick: _onPick),
        data: (book) {
          final options = decide(scan, book.byId(scan.categoryId));
          if (options.isEmpty) {
            return _NoScan(failure: ScanFailure.unrecognized, onPick: _onPick);
          }
          final rule = book.byId(scan.categoryId);
          return _Options(
            scan: scan,
            options: options,
            hasDropOffs: rule != null && rule.osmFilter.isNotEmpty,
          );
        },
      );
    }

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _AppBar(title: scan == null ? 'What is it?' : 'Result'),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }

  void _onPick(DisposalRule rule) {
    setState(() => _picked = scanFromRule(rule));
  }
}

/// A scan the user chose by hand: full confidence, no condition or freshness
/// information, never reusable. Food therefore lands on "Use it up soon".
ScanResult scanFromRule(DisposalRule rule) => ScanResult(
  itemName: rule.name,
  kind: rule.kind,
  categoryId: rule.id,
  confidence: 1.0,
  condition: Condition.good,
  daysLeft: null,
  reusable: false,
);

class _AppBar extends StatelessWidget {
  const _AppBar({required this.title});

  final String title;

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
          Text(title, style: Theme.of(context).textTheme.titleMedium),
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
  const _Options({
    required this.scan,
    required this.options,
    required this.hasDropOffs,
  });

  final ScanResult scan;
  final List<ActionOption> options;

  /// False when the category has no drop-off search (empty `osmFilter`): the
  /// Toss block then says "See how" instead of "See drop-offs".
  final bool hasDropOffs;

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
          hasDropOffs: hasDropOffs,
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

String _whereLabel(Tier tier, {required bool hasDropOffs}) => switch (tier) {
  Tier.use => 'See how',
  Tier.give => 'Give it away',
  Tier.toss => hasDropOffs ? 'See drop-offs' : 'See how',
};

class _TallBlock extends StatelessWidget {
  const _TallBlock({
    required this.option,
    required this.hazardous,
    required this.hasDropOffs,
    required this.onTap,
    this.daysLeft,
  });

  final ActionOption option;
  final bool hazardous;
  final bool hasDropOffs;

  /// Time left for fresh food on the USE block; draws the days bar.
  final int? daysLeft;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = Tokens.onTier(option.tier);
    return Semantics(
      button: true,
      label: '${option.title}. ${option.subtitle}',
      onTap: onTap,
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
                              _whereLabel(option.tier, hasDropOffs: hasDropOffs),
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
      onTap: onTap,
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
    "Can't reach the scanner right now. Pick what it is instead.",
  ScanFailure.timeout =>
    'That took too long. Try again, or pick what it is from the list.',
  ScanFailure.unrecognized ||
  null => "We couldn't tell what that is. Pick what it is from the list.",
};

/// No usable scan: why (when known), then the category picker.
class _NoScan extends ConsumerWidget {
  const _NoScan({required this.failure, required this.onPick});

  final ScanFailure? failure;
  final void Function(DisposalRule) onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(ruleBookProvider);
    // A bare "Pick from list" (no scan, no failure) needs no apology.
    final message = failure == null ? null : _failureMessage(failure);
    return ListView(
      key: const ValueKey('result-no-scan'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
      children: [
        if (message != null) ...[
          _Banner(
            message: message,
            offline: failure == ScanFailure.offline,
          ),
          const SizedBox(height: 12),
        ],
        rules.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => const _Banner(
            message: "Couldn't load the list. Go back and try again.",
          ),
          data: (book) => CategoryPicker(rules: book.all, onPick: onPick),
        ),
      ],
    );
  }
}

/// Warning banner as in the design: amber ground, icon, message. The
/// cloud-off icon is only for the offline case; everything else gets a
/// neutral info icon.
class _Banner extends StatelessWidget {
  const _Banner({required this.message, this.offline = false});

  final String message;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const ValueKey('result-banner'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: Tokens.warnBanner,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                offline ? Icons.cloud_off_outlined : Icons.info_outline,
                size: 18,
                color: Tokens.ink,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontFamily: Tokens.bodyFont,
                  fontSize: 14,
                  height: 1.4,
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
