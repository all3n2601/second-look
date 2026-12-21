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
) =>
    () => resolveDiversionLog(ref, tier, categoryId)();

/// Like [logDiversionFor] but reads the providers now, so the returned action
/// does not touch [ref] and still completes if the screen is disposed first.
/// Use it before an await when the action runs after one.
Future<void> Function() resolveDiversionLog(
  WidgetRef ref,
  Tier tier,
  String categoryId,
) {
  final book = ref.read(ruleBookProvider.future);
  final log = ref.read(diversionLoggerProvider);
  return () async {
    DisposalRule? rule;
    try {
      rule = (await book).byId(categoryId);
    } catch (_) {
      rule = null;
    }
    if (rule == null) return;
    // Tossing something the guidance sends to the trash anyway is not a
    // diversion, so it is never logged.
    if (tier == Tier.toss && !rule.divertsFromTrash) return;
    await log(tier, rule);
  };
}
