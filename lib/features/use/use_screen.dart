import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/decision_engine.dart';
import '../../core/models.dart';
import '../../providers.dart';
import '../../data/scan_api.dart';
import '../../theme/tokens.dart';
import '../../widgets/days_bar.dart';
import '../../widgets/stamp_badge.dart';
import '../shared/log_diversion.dart';
import '../toss/toss_screen.dart' show LoadingRow, MarkDoneButton, ScreenFrame;

const String kNoRecipesTip = 'Cook it, freeze it, or blend it into something.';
const String kNoReuseTip = 'Nothing to try here. Give it away or toss it.';
const String kUseNotOffered = "Use isn't offered for this item.";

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

class UseScreen extends ConsumerWidget {
  const UseScreen({super.key, required this.scan, this.onDone});

  final ScanResult scan;

  /// Called by "Mark done". Defaults to logging a USE diversion for
  /// [scan]'s category; tests inject their own.
  final Future<void> Function()? onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ScreenFrame(
      title: 'Use',
      footer: MarkDoneButton(
        onDone: onDone ?? logDiversionFor(ref, Tier.use, scan.categoryId),
      ),
      child: scan.kind == ItemKind.food
          ? _FoodBody(scan: scan)
          : _ObjectBody(scan: scan),
    );
  }
}

/// Tall green block: stamp, item name, then [children] (all in white).
class _UseBlock extends StatelessWidget {
  const _UseBlock({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    const fg = Colors.white;
    return Container(
      constraints: const BoxConstraints(minHeight: 200),
      decoration: BoxDecoration(
        color: Tokens.use,
        borderRadius: BorderRadius.circular(6),
      ),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Align(
            alignment: Alignment.topRight,
            child: StampBadge(tier: Tier.use, size: StampSize.small, color: fg),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: Tokens.bodyFont,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              height: 1.2,
              color: fg,
            ),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

TextStyle _onGreen({double size = 16, FontWeight? weight}) => TextStyle(
  fontFamily: Tokens.bodyFont,
  fontSize: size,
  fontWeight: weight,
  height: 1.45,
  color: Colors.white,
);

class _FoodBody extends ConsumerWidget {
  const _FoodBody({required this.scan});

  final ScanResult scan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = scan.daysLeft;
    final recipes = ref.watch(
      recipesProvider((name: scan.itemName, days: days)),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
      children: [
        _UseBlock(
          title: scan.itemName,
          children: [
            Text(
              foodUseLabel(days),
              style: _onGreen(size: 17, weight: FontWeight.w600),
            ),
            if (days != null) ...[
              const SizedBox(height: 10),
              DaysBar(daysLeft: days, color: Colors.white),
            ],
          ],
        ),
        const SizedBox(height: 14),
        ...recipes.when(
          loading: () => const [LoadingRow(label: 'Finding recipes')],
          error: (_, _) => const [_PlainTip()],
          data: (list) => list.isEmpty
              ? const [_PlainTip()]
              : [
                  for (var i = 0; i < list.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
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

class _PlainTip extends StatelessWidget {
  const _PlainTip();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('use-plain-tip'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Tokens.card,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(kNoRecipesTip, style: Theme.of(context).textTheme.bodyMedium),
    );
  }
}

class _RecipeTile extends StatefulWidget {
  const _RecipeTile({
    required this.index,
    required this.recipe,
    required this.initiallyExpanded,
  });

  final int index;
  final Recipe recipe;
  final bool initiallyExpanded;

  @override
  State<_RecipeTile> createState() => _RecipeTileState();
}

class _RecipeTileState extends State<_RecipeTile> {
  late bool _open = widget.initiallyExpanded;

  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = reduced ? Duration.zero : const Duration(milliseconds: 180);
    return Container(
      decoration: BoxDecoration(
        color: Tokens.card,
        borderRadius: BorderRadius.circular(4),
      ),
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
            child: InkWell(
              key: ValueKey('recipe-header-${widget.index}'),
              onTap: _toggle,
              borderRadius: BorderRadius.circular(4),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.recipe.title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedRotation(
                        turns: _open ? 0.25 : 0,
                        duration: duration,
                        child: const Icon(
                          Icons.chevron_right,
                          size: 22,
                          color: Tokens.ink,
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
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < widget.recipe.steps.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 22,
                                  child: Text(
                                    '${i + 1}.',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    widget.recipe.steps[i],
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: Tokens.ink2,
                                      fontSize: 14,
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
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => _block(_fallback()),
      data: (book) {
        // Only objects are ever offered a reuse tip (never hazardous items,
        // even where their rule happens to carry one).
        final tip = scan.kind == ItemKind.object
            ? book.byId(scan.categoryId)?.reuseTip?.trim()
            : null;
        return _block((tip == null || tip.isEmpty) ? _fallback() : tip);
      },
    );
  }

  String _fallback() =>
      scan.kind == ItemKind.object ? kNoReuseTip : kUseNotOffered;

  Widget _block(String text) => ListView(
    padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
    children: [
      _UseBlock(
        title: scan.itemName,
        children: [
          Text(text, key: const ValueKey('use-reuse-tip'), style: _onGreen()),
        ],
      ),
    ],
  );
}
