import 'package:flutter/material.dart';

import '../../core/disposal_rules.dart';
import '../../core/models.dart';
import '../../theme/tokens.dart';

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

Color _kindColor(ItemKind kind) => switch (kind) {
  ItemKind.hazardous => Tokens.toss,
  ItemKind.food => Tokens.use,
  ItemKind.object || ItemKind.unknown => Tokens.give,
};

/// Search field plus the rules grouped by kind. Not scrollable itself: place
/// it inside a scrolling parent.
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
      children
        ..add(_GroupHeading(label: label))
        ..add(const SizedBox(height: 8));
      for (final rule in inGroup) {
        children
          ..add(_RuleRow(rule: rule, onTap: () => widget.onPick(rule)))
          ..add(const SizedBox(height: 8));
      }
      children.add(const SizedBox(height: 4));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('picker-search'),
          controller: _controller,
          textInputAction: TextInputAction.search,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (v) => setState(() => _query = v),
          style: const TextStyle(
            fontFamily: Tokens.bodyFont,
            fontSize: 15,
            color: Tokens.ink,
          ),
          decoration: InputDecoration(
            hintText: 'Search items',
            hintStyle: const TextStyle(
              fontFamily: Tokens.bodyFont,
              fontSize: 15,
              color: Tokens.ink2,
            ),
            prefixIcon: const Icon(Icons.search, size: 20, color: Tokens.ink2),
            filled: true,
            fillColor: Tokens.card,
            isDense: false,
            constraints: const BoxConstraints(minHeight: 48),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            border: _border,
            enabledBorder: _border,
            focusedBorder: _border,
          ),
        ),
        const SizedBox(height: 12),
        if (children.isEmpty)
          const Padding(
            key: ValueKey('picker-empty'),
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No match. Try another word.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: Tokens.bodyFont,
                fontSize: 15,
                color: Tokens.ink2,
              ),
            ),
          )
        else
          ...children,
      ],
    );
  }
}

const _border = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(6)),
  borderSide: BorderSide(color: Tokens.ink, width: 2),
);

class _GroupHeading extends StatelessWidget {
  const _GroupHeading({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        label,
        style: const TextStyle(
          fontFamily: Tokens.bodyFont,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: Tokens.ink2,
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
    return Semantics(
      button: true,
      label: rule.name,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('picker-row-${rule.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: Tokens.card,
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(4),
            ),
            border: Border(
              left: BorderSide(color: _kindColor(rule.kind), width: 6),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  rule.name,
                  style: const TextStyle(
                    fontFamily: Tokens.bodyFont,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Tokens.ink,
                  ),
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
