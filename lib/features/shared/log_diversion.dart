import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/disposal_rules.dart';
import '../../core/models.dart';
import '../../providers.dart';

/// Default "Mark done" action for a screen whose item has category
/// [categoryId]: logs one diversion at [tier] using that category's rule.
///
/// A category without a rule (or a rule book that failed to load) logs nothing
/// and does not throw. A failed local write does throw, so "Mark done" can
/// tell the user it was not saved.
Future<void> Function() logDiversionFor(
  WidgetRef ref,
  Tier tier,
  String categoryId,
) {
  return () async {
    // Resolve providers before the first await, so the action still completes
    // if the screen is left while it runs.
    final book = ref.read(ruleBookProvider.future);
    final log = ref.read(diversionLoggerProvider);
    DisposalRule? rule;
    try {
      rule = (await book).byId(categoryId);
    } catch (_) {
      rule = null;
    }
    if (rule == null) return;
    await log(tier, rule);
  };
}
