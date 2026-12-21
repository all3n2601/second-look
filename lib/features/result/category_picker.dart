import 'package:flutter/material.dart';

import '../../core/disposal_rules.dart';
import '../../core/models.dart';
import '../../theme/tokens.dart';
import '../../widgets/widgets.dart';
import '../shared/kind_icon.dart';

/// Case-insensitive search over a rule's name and id. Every word of [query]
/// must appear somewhere in them, in any order. A blank query matches all.
bool ruleMatches(DisposalRule rule, String query) {
  final words = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty);
  final haystack = '${rule.name} ${rule.id}'.toLowerCase();
  return words.every(haystack.contains);
}

const _groups = <(ItemKind, String)>[
  (ItemKind.hazardous, 'Hazardous'),
  (ItemKind.food, 'Food'),
  (ItemKind.object, 'Household items'),
];

Color _kindTint(ItemKind kind) => switch (kind) {
  ItemKind.hazardous => Tokens.tossTint,
  ItemKind.food => Tokens.useTint,
  ItemKind.object || ItemKind.unknown => Tokens.giveTint,
};

/// Search field plus the rules grouped by kind, each with an emoji tile. Not
/// scrollable itself: place it inside a scrolling parent.
class CategoryPicker extends StatefulWidget {
  const CategoryPicker({super.key, required this.rules, required this.onPick});

  final List<DisposalRule> rules;
  final void Function(DisposalRule) onPick;

  @override
  State<CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<CategoryPicker> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final matches = widget.rules.where((r) => ruleMatches(r, _query)).toList();
    final children = <Widget>[];
    for (final (kind, label) in _groups) {
      final inGroup = matches.where((r) => r.kind == kind).toList();
      if (inGroup.isEmpty) continue;
      children.add(
        PebbleSectionHeader(
          label,
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
        ),
      );
      for (final rule in inGroup) {
        children
          ..add(_RuleRow(rule: rule, onTap: () => widget.onPick(rule)))
          ..add(const SizedBox(height: 8));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SearchField(
          controller: _controller,
          onChanged: (v) => setState(() => _query = v),
        ),
        if (children.isEmpty)
          const Padding(
            key: ValueKey('picker-empty'),
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Text(
              'No match. Try another word.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: Tokens.muted,
              ),
            ),
          )
        else
          ...children,
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Tokens.surface,
        borderRadius: BorderRadius.circular(Tokens.rPill),
        boxShadow: Tokens.cardShadow,
      ),
      child: TextField(
        key: const ValueKey('picker-search'),
        controller: controller,
        textInputAction: TextInputAction.search,
        autocorrect: false,
        enableSuggestions: false,
        onChanged: onChanged,
        cursorColor: Tokens.ink,
        style: const TextStyle(
          fontFamily: Tokens.fontFamily,
          fontWeight: FontWeight.w700,
          fontSize: 16,
          color: Tokens.ink,
        ),
        decoration: InputDecoration(
          hintText: 'Search items',
          hintStyle: const TextStyle(
            fontFamily: Tokens.fontFamily,
            fontWeight: FontWeight.w700,
            fontSize: 16,
            color: Tokens.faint,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 22,
            color: Tokens.muted,
          ),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: Tokens.muted,
                    ),
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                  ),
          ),
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          constraints: const BoxConstraints(minHeight: 52),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 14,
          ),
        ),
      ),
    );
  }
}

class _RuleRow extends StatelessWidget {
  const _RuleRow({required this.rule, required this.onTap});

  final DisposalRule rule;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final emoji = rule.emoji.isEmpty ? kindEmoji(rule.kind) : rule.emoji;
    return KeyedSubtree(
      key: ValueKey('picker-row-${rule.id}'),
      child: PebbleCard(
        onTap: onTap,
        semanticLabel: rule.name,
        radius: Tokens.rCard,
        padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Tokens.minTap + 4),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _kindTint(rule.kind),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Text(
                    emoji,
                    style: const TextStyle(fontSize: 24, height: 1),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  rule.name,
                  style: const TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    height: 1.25,
                    color: Tokens.ink,
                  ),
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
        ),
      ),
    );
  }
}
