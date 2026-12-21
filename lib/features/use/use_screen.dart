import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/decision_engine.dart';
import '../../core/haptics.dart';
import '../../core/models.dart';
import '../../data/scan_api.dart';
import '../../providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/widgets.dart';
import '../shared/log_diversion.dart';

const String kNoRecipesTip = 'Cook it, freeze it, or blend it into something.';
const String kNoReuseTip = 'Nothing to try here. Give it away or toss it.';
const String kUseNotOffered = "Use isn't offered for this item.";

/// Completion button text and its confirmation toast.
const String kUsedItLabel = 'I used it';
const String kUsedItToast = 'Logged: I used it';
const String kSaveFailedToast = "Couldn't save that. Try again.";

typedef RecipeKey = ({String name, int? days});

/// Recipes for a food item. A failure of any kind (including the API not being
/// configured) is an empty list: the screen shows a plain tip, never an error.
final recipesProvider = FutureProvider.autoDispose
    .family<List<Recipe>, RecipeKey>((ref, key) async {
      try {
        final api = await ref.watch(scanApiProvider.future);
        return await api.recipes(key.name, key.days);
      } catch (_) {
        return const [];
      }
    });

/// Back: pop when there is history, otherwise go to the scan tab. Without a
/// router (plain Navigator, as in tests) it pops the current route if it can.
void _leave(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null) {
    Navigator.of(context).maybePop();
  } else if (router.canPop()) {
    router.pop();
  } else {
    router.go('/scan');
  }
}

/// After a successful "I used it": go to the Scan tab root so the item's other
/// options cannot be logged a second time from Result.
void _leaveToScan(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null) {
    Navigator.of(context).maybePop();
  } else {
    router.go('/scan');
  }
}

class UseScreen extends ConsumerWidget {
  const UseScreen({super.key, required this.scan, this.onDone});

  final ScanResult scan;

  /// Called by "I used it". Defaults to logging a USE diversion for
  /// [scan]'s category; tests inject their own.
  final Future<void> Function()? onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PebbleScaffold(
      title: 'Use it',
      showBack: true,
      onBack: () => _leave(context),
      bottom: _DoneButton(
        onDone: onDone ?? logDiversionFor(ref, Tier.use, scan.categoryId),
      ),
      body: scan.kind == ItemKind.food
          ? _FoodBody(scan: scan)
          : _ObjectBody(scan: scan),
    );
  }
}

/// Pinned "I used it": logs the diversion, confirms, then leaves to Scan.
class _DoneButton extends ConsumerStatefulWidget {
  const _DoneButton({required this.onDone});

  final Future<void> Function() onDone;

  @override
  ConsumerState<_DoneButton> createState() => _DoneButtonState();
}

class _DoneButtonState extends ConsumerState<_DoneButton> {
  bool _busy = false;

  Future<void> _press() async {
    if (_busy) return;
    setState(() => _busy = true);
    tapHaptic(ref);
    final messenger = ScaffoldMessenger.of(context);
    var ok = true;
    try {
      await widget.onDone();
    } catch (_) {
      ok = false;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 96),
          content: Text(ok ? kUsedItToast : kSaveFailedToast),
        ),
      );
    // The user may have left (Back) while onDone ran: then there is nothing
    // to leave, and popping would remove the screen underneath.
    if (!mounted) return;
    if (ok) {
      successHaptic(ref);
      _leaveToScan(context);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => PebbleButton(
    label: kUsedItLabel,
    tier: Tier.use,
    icon: Icons.check_rounded,
    onPressed: _busy ? null : _press,
  );
}

/// Emoji for the item's medallion: the rule's own, else a sensible default.
String _emojiFor(WidgetRef ref, ScanResult scan) {
  final book = ref.watch(ruleBookProvider).value;
  final emoji = book?.byId(scan.categoryId)?.emoji ?? '';
  if (emoji.isNotEmpty) return emoji;
  return scan.kind == ItemKind.food ? '🍽️' : '♻️';
}

TextStyle _onGreen({
  double size = 16,
  FontWeight weight = FontWeight.w700,
  double height = 1.4,
}) => TextStyle(
  fontFamily: Tokens.fontFamily,
  fontSize: size,
  fontWeight: weight,
  height: height,
  color: Tokens.onTier(Tier.use),
);

/// The green answer card: medallion and item name on top, then [children].
class _AnswerCard extends StatelessWidget {
  const _AnswerCard({
    required this.emoji,
    required this.title,
    required this.children,
  });

  final String emoji;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return PebbleCard(
      color: Tokens.use,
      radius: Tokens.rHero,
      padding: const EdgeInsets.all(22),
      shadowColor: Tokens.use,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Medallion.tier(tier: Tier.use, emoji: emoji, size: 68),
              const SizedBox(width: 16),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: _onGreen(size: 21, weight: FontWeight.w900, height: 1.2),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          ...children,
        ],
      ),
    );
  }
}

class _FoodBody extends ConsumerWidget {
  const _FoodBody({required this.scan});

  final ScanResult scan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = scan.daysLeft;
    final recipes = ref.watch(
      recipesProvider((name: scan.itemName, days: days)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AnswerCard(
          emoji: _emojiFor(ref, scan),
          title: scan.itemName,
          children: [
            Text(
              foodUseLabel(days),
              style: _onGreen(size: 30, weight: FontWeight.w900, height: 1.15),
            ),
            if (days != null) ...[
              const SizedBox(height: 14),
              DaysBar(daysLeft: days, color: Tokens.onTier(Tier.use)),
            ],
          ],
        ),
        const PebbleSectionHeader(
          'Ways to use it up',
          padding: EdgeInsets.fromLTRB(4, 26, 4, 12),
        ),
        ...recipes.when(
          loading: () => const [_RecipeSkeletons()],
          error: (_, _) => const [_PlainTip()],
          data: (list) => list.isEmpty
              ? const [_PlainTip()]
              : [
                  for (var i = 0; i < list.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    _RecipeTile(
                      index: i,
                      recipe: list[i],
                      initiallyExpanded: i == 0,
                    ),
                  ],
                ],
        ),
      ],
    );
  }
}

/// Friendly stand-in when there are no recipes (none found, or they could not
/// be fetched): the plain cooking tip, never an error.
class _PlainTip extends StatelessWidget {
  const _PlainTip();

  @override
  Widget build(BuildContext context) {
    return PebbleCard(
      key: const ValueKey('use-plain-tip'),
      radius: Tokens.rCard,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const PebbleLeading(
            emoji: '🥣',
            tint: Tokens.useTint,
            ink: Tokens.useInk,
            size: 48,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              kNoRecipesTip,
              style: const TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: FontWeight.w700,
                fontSize: 16,
                height: 1.4,
                color: Tokens.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pulsing placeholder cards while recipes load.
class _RecipeSkeletons extends StatefulWidget {
  const _RecipeSkeletons({this.label = 'Finding recipes'});

  final String label;

  @override
  State<_RecipeSkeletons> createState() => _RecipeSkeletonsState();
}

class _RecipeSkeletonsState extends State<_RecipeSkeletons>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = motionReduced(context);
    if (reduced && _started) {
      _pulse.stop();
      _started = false;
    } else if (!reduced && !_started) {
      _pulse.repeat(reverse: true);
      _started = true;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: widget.label,
      child: ExcludeSemantics(
        child: Column(
          key: const ValueKey('recipe-skeletons'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedBuilder(
              animation: _pulse,
              builder: (context, child) =>
                  Opacity(opacity: 0.55 + 0.45 * _pulse.value, child: child),
              child: Column(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    const _SkeletonCard(),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: Text(
                widget.label,
                style: const TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: Tokens.muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) {
    Widget bar(double? width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Tokens.track,
        borderRadius: BorderRadius.circular(height / 2),
      ),
    );
    return PebbleCard(
      radius: Tokens.rCard,
      shadow: false,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Tokens.track,
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bar(double.infinity, 14),
                const SizedBox(height: 10),
                bar(120, 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecipeTile extends ConsumerStatefulWidget {
  const _RecipeTile({
    required this.index,
    required this.recipe,
    required this.initiallyExpanded,
  });

  final int index;
  final Recipe recipe;
  final bool initiallyExpanded;

  @override
  ConsumerState<_RecipeTile> createState() => _RecipeTileState();
}

class _RecipeTileState extends ConsumerState<_RecipeTile> {
  late bool _open = widget.initiallyExpanded;

  void _toggle() {
    tapHaptic(ref);
    setState(() => _open = !_open);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = motionReduced(context);
    final duration = motionDuration(context, const Duration(milliseconds: 200));
    final steps = widget.recipe.steps;
    return PebbleCard(
      radius: Tokens.rCard,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            button: true,
            expanded: _open,
            label: widget.recipe.title,
            onTap: _toggle,
            excludeSemantics: true,
            child: PressScale(
              onTap: _toggle,
              scale: 0.985,
              child: ConstrainedBox(
                key: ValueKey('recipe-header-${widget.index}'),
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Row(
                    children: [
                      const PebbleLeading(
                        emoji: '🍳',
                        tint: Tokens.useTint,
                        ink: Tokens.useInk,
                        size: 44,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          widget.recipe.title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: Tokens.fontFamily,
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                            height: 1.25,
                            color: Tokens.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedRotation(
                        turns: _open ? 0.25 : 0,
                        duration: duration,
                        child: const Icon(
                          Icons.chevron_right_rounded,
                          size: 26,
                          color: Tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _maybeAnimateSize(
            reduced: reduced,
            duration: duration,
            child: _open
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < steps.length; i++)
                          Padding(
                            padding: EdgeInsets.only(
                              bottom: i == steps.length - 1 ? 0 : 12,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 26,
                                  height: 26,
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(
                                    color: Tokens.useTint,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(
                                    '${i + 1}',
                                    style: const TextStyle(
                                      fontFamily: Tokens.fontFamily,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13,
                                      color: Tokens.useInk,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      steps[i],
                                      style: const TextStyle(
                                        fontFamily: Tokens.fontFamily,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 15,
                                        height: 1.45,
                                        color: Tokens.ink,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

/// [AnimatedSize] cannot take a zero duration, so reduced motion skips it.
Widget _maybeAnimateSize({
  required bool reduced,
  required Duration duration,
  required Widget child,
}) => reduced
    ? child
    : AnimatedSize(
        duration: duration,
        alignment: Alignment.topCenter,
        child: child,
      );

class _ObjectBody extends ConsumerWidget {
  const _ObjectBody({required this.scan});

  final ScanResult scan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(ruleBookProvider);
    return rules.when(
      loading: () => const _RecipeSkeletons(label: 'Loading'),
      error: (_, _) => _card(ref, _fallback(), isTip: false),
      data: (book) {
        // Only objects are ever offered a reuse tip (never hazardous items,
        // even where their rule happens to carry one).
        final tip = scan.kind == ItemKind.object
            ? book.byId(scan.categoryId)?.reuseTip?.trim()
            : null;
        final hasTip = tip != null && tip.isNotEmpty;
        return _card(ref, hasTip ? tip : _fallback(), isTip: hasTip);
      },
    );
  }

  String _fallback() =>
      scan.kind == ItemKind.object ? kNoReuseTip : kUseNotOffered;

  Widget _card(WidgetRef ref, String text, {required bool isTip}) => _AnswerCard(
    emoji: _emojiFor(ref, scan),
    title: scan.itemName,
    children: [
      if (isTip) ...[
        Text(
          'A way to reuse it',
          style: _onGreen(size: 14, weight: FontWeight.w800).copyWith(
            color: Tokens.onTier(Tier.use).withValues(alpha: 0.85),
          ),
        ),
        const SizedBox(height: 6),
      ],
      Text(
        text,
        key: const ValueKey('use-reuse-tip'),
        style: _onGreen(size: 19, weight: FontWeight.w800, height: 1.35),
      ),
    ],
  );
}
