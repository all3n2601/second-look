import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/decision_engine.dart';
import '../../core/disposal_rules.dart';
import '../../core/haptics.dart';
import '../../core/models.dart';
import '../../data/scan_api.dart';
import '../../providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/widgets.dart';
import '../shared/kind_icon.dart';
import 'category_picker.dart';
import 'result_args.dart';

/// Confidence at or above this reads "We're pretty sure"; below it "Best guess".
const double kSureConfidence = 0.85;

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

  void _onPick(DisposalRule rule) {
    tapHaptic(ref);
    setState(() => _picked = scanFromRule(rule));
  }

  @override
  Widget build(BuildContext context) {
    final scan = _picked ?? widget.args.scan;
    final actions = const [PebbleGearButton()];
    if (scan == null) return _noScan(actions);

    final rules = ref.watch(ruleBookProvider);
    return rules.when(
      loading: () => PebbleScaffold(
        showBack: true,
        actions: actions,
        scroll: false,
        body: const Center(child: CircularProgressIndicator()),
      ),
      // Without rules nothing can be recommended: same as no usable scan.
      error: (_, _) => _noScan(actions, failure: ScanFailure.unrecognized),
      data: (book) {
        final rule = book.byId(scan.categoryId);
        final options = decide(scan, rule);
        if (options.isEmpty) {
          return _noScan(actions, failure: ScanFailure.unrecognized);
        }
        return PebbleScaffold(
          showBack: true,
          actions: actions,
          body: _Options(
            // A fresh State per category, so the hazard haptic fires per result.
            key: ValueKey('result-${scan.categoryId}'),
            scan: scan,
            rule: rule,
            options: options,
            pickedByHand: _picked != null,
            photo: widget.args.photo,
          ),
        );
      },
    );
  }

  Widget _noScan(List<Widget> actions, {ScanFailure? failure}) {
    return PebbleScaffold(
      title: 'What is it?',
      showBack: true,
      actions: actions,
      scroll: false,
      body: _NoScan(failure: failure ?? widget.args.failure, onPick: _onPick),
    );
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

String _tierLabel(Tier tier) => switch (tier) {
  Tier.use => 'Use it',
  Tier.give => 'Give it',
  Tier.toss => 'Toss it right',
};

String _tierEmoji(Tier tier) => switch (tier) {
  Tier.use => '🌱',
  Tier.give => '💙',
  Tier.toss => '📍',
};

String _actionLabel(Tier tier, {required bool hasDropOffs}) => switch (tier) {
  Tier.use => 'See how',
  Tier.give => 'Give it away',
  Tier.toss => hasDropOffs ? 'See drop-offs' : 'See how',
};

class _Options extends ConsumerStatefulWidget {
  const _Options({
    super.key,
    required this.scan,
    required this.rule,
    required this.options,
    required this.pickedByHand,
    this.photo,
  });

  final ScanResult scan;
  final DisposalRule? rule;
  final List<ActionOption> options;
  final bool pickedByHand;
  final Uint8List? photo;

  @override
  ConsumerState<_Options> createState() => _OptionsState();
}

class _OptionsState extends ConsumerState<_Options> {
  bool get _hazardous => widget.scan.kind == ItemKind.hazardous;

  @override
  void initState() {
    super.initState();
    // A hazardous result opens with a firm tap, never a celebratory one.
    if (_hazardous) warnHaptic(ref);
  }

  void _go(ActionOption option) {
    tapHaptic(ref);
    _open(context, option, widget.scan);
  }

  @override
  Widget build(BuildContext context) {
    final scan = widget.scan;
    final rule = widget.rule;
    final options = widget.options;
    final winner = options.first;
    final nudges = ref.watch(settingsProvider).showHazardNudges;
    final emoji = (rule == null || rule.emoji.isEmpty)
        ? kindEmoji(scan.kind)
        : rule.emoji;
    final sure = scan.confidence >= kSureConfidence;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Center(
          child: Medallion.tier(
            key: const ValueKey('result-medallion'),
            tier: winner.tier,
            emoji: emoji,
            image: widget.photo == null ? null : MemoryImage(widget.photo!),
            size: 112,
            semanticLabel: widget.photo == null
                ? scan.itemName
                : 'Your photo of ${scan.itemName}',
          ),
        ),
        const SizedBox(height: 22),
        Semantics(
          header: true,
          child: Text(
            scan.itemName,
            key: const ValueKey('result-item-name'),
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w900,
              fontSize: 28,
              height: 1.12,
              color: Tokens.ink,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: widget.pickedByHand
              ? const PebbleChip(
                  key: ValueKey('result-confidence'),
                  label: 'You picked this',
                  icon: Icons.touch_app_rounded,
                )
              : PebbleChip(
                  key: const ValueKey('result-confidence'),
                  label: sure ? "We're pretty sure" : 'Best guess',
                  icon: sure
                      ? Icons.check_circle_rounded
                      : Icons.help_outline_rounded,
                  tint: sure ? Tokens.useTint : Tokens.surface,
                  ink: sure ? Tokens.useInk : Tokens.muted,
                ),
        ),
        const SizedBox(height: 22),
        _AnswerCard(
          option: winner,
          headline: rule?.headline ?? '',
          hazardous: _hazardous,
          hasDropOffs: rule != null && rule.osmFilter.isNotEmpty,
          daysLeft: scan.kind == ItemKind.food && winner.tier == Tier.use
              ? scan.daysLeft
              : null,
          onPressed: () => _go(winner),
        ),
        for (var i = 1; i < options.length; i++) ...[
          const SizedBox(height: 12),
          _QuietCard(
            key: ValueKey('result-row-$i'),
            option: options[i],
            onTap: () => _go(options[i]),
          ),
        ],
        if (_hazardous && nudges) ...[
          const SizedBox(height: 16),
          _HazardNudges(hazard: rule?.hazard ?? ''),
        ],
      ],
    );
  }
}

/// The winning tier's card: its colour, the one-sentence answer, one button.
/// Eases in once (skipped for hazardous items and when motion is reduced).
class _AnswerCard extends StatelessWidget {
  const _AnswerCard({
    required this.option,
    required this.headline,
    required this.hazardous,
    required this.hasDropOffs,
    required this.onPressed,
    this.daysLeft,
  });

  final ActionOption option;
  final String headline;
  final bool hazardous;
  final bool hasDropOffs;
  final int? daysLeft;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final fg = Tokens.onTier(option.tier);
    final answer = headline.isEmpty ? option.subtitle : headline;
    // Toss subtitles repeat the headline; Use and Give carry extra detail
    // (days left, the reuse tip) worth keeping.
    final showSubtitle = option.tier != Tier.toss && option.subtitle != answer;

    final card = GestureDetector(
      key: const ValueKey('result-block'),
      behavior: HitTestBehavior.opaque,
      // Whole card is a bigger target; the button is the one semantic action.
      onTap: onPressed,
      child: PebbleCard(
        color: Tokens.tierColor(option.tier),
        radius: Tokens.rHero,
        shadowColor: Tokens.tierColor(option.tier),
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TierPill(tier: option.tier, color: fg),
            const SizedBox(height: 16),
            if (hazardous) ...[
              Text(
                "Don't put it in the bin",
                key: const ValueKey('hazard-first-line'),
                style: TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w900,
                  fontSize: 28,
                  height: 1.1,
                  color: fg,
                ),
              ),
              const SizedBox(height: 10),
            ],
            Text(
              answer,
              key: const ValueKey('result-headline'),
              style: TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: hazardous ? FontWeight.w700 : FontWeight.w900,
                fontSize: hazardous ? 18 : 26,
                height: hazardous ? 1.3 : 1.15,
                color: fg,
              ),
            ),
            if (showSubtitle) ...[
              const SizedBox(height: 10),
              Text(
                option.subtitle,
                key: const ValueKey('option-subtitle'),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  height: 1.35,
                  color: fg,
                ),
              ),
            ],
            if (daysLeft != null) ...[
              const SizedBox(height: 14),
              DaysBar(daysLeft: daysLeft!, color: fg),
            ],
            const SizedBox(height: 20),
            PebbleButton(
              key: const ValueKey('result-action'),
              label: _actionLabel(option.tier, hasDropOffs: hasDropOffs),
              tier: option.tier,
              style: PebbleButtonStyle.tonal,
              onPressed: onPressed,
            ),
          ],
        ),
      ),
    );

    if (hazardous || motionReduced(context)) return card;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 18),
          child: child,
        ),
      ),
      child: card,
    );
  }
}

/// Small translucent label naming the action ("Use it", "Toss it right").
class _TierPill extends StatelessWidget {
  const _TierPill({required this.tier, required this.color});

  final Tier tier;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(Tokens.rPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Text(
              _tierEmoji(tier),
              style: const TextStyle(fontSize: 14, height: 1),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              _tierLabel(tier),
              style: TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: FontWeight.w900,
                fontSize: 14,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A non-winning option: white card, tier-coloured title, the reason.
class _QuietCard extends StatelessWidget {
  const _QuietCard({super.key, required this.option, required this.onTap});

  final ActionOption option;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PebbleCard(
      onTap: onTap,
      semanticLabel: '${_tierLabel(option.tier)}. ${option.subtitle}',
      radius: Tokens.rCard,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Row(
        children: [
          ExcludeSemantics(
            child: PebbleLeading(
              emoji: _tierEmoji(option.tier),
              tint: Tokens.tierTint(option.tier),
              ink: Tokens.tierInk(option.tier),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _tierLabel(option.tier),
                  style: TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                    color: Tokens.tierInk(option.tier),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  option.subtitle,
                  key: const ValueKey('option-subtitle'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    height: 1.35,
                    color: Tokens.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.chevron_right_rounded,
            size: 22,
            color: Tokens.faint,
          ),
        ],
      ),
    );
  }
}

/// Optional extra reminders for hazardous items (settings.showHazardNudges).
/// The core "Don't put it in the bin" line lives on the answer card and is
/// always shown.
class _HazardNudges extends StatelessWidget {
  const _HazardNudges({required this.hazard});

  final String hazard;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('hazard-nudges'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hazard.isNotEmpty) ...[
          PebbleNotice(emoji: '⚠️', text: hazard),
          const SizedBox(height: 10),
        ],
        const PebbleNotice.tip(
          icon: Icons.info_outline_rounded,
          text: "Use and Give aren't offered for hazardous items.",
        ),
      ],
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
      padding: const EdgeInsets.only(top: 12, bottom: 12),
      children: [
        if (message != null) ...[
          Semantics(
            container: true,
            liveRegion: true,
            child: PebbleNotice(
              key: const ValueKey('result-banner'),
              icon: failure == ScanFailure.offline
                  ? Icons.cloud_off_outlined
                  : Icons.info_outline,
              text: message,
            ),
          ),
          const SizedBox(height: 14),
        ],
        rules.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => const PebbleNotice.error(
            text: "Couldn't load the list. Go back and try again.",
          ),
          data: (book) => CategoryPicker(rules: book.all, onPick: onPick),
        ),
      ],
    );
  }
}
