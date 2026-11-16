import 'disposal_rules.dart';
import 'models.dart';

/// Scans below this confidence are not acted on; the user picks a category.
const double kMinConfidence = 0.6;

/// CO2e saved per tier, as a share of the rule's `co2ePerItem`. These factors
/// are our own estimates.
const Map<Tier, double> kTierCo2eFactor = {
  Tier.use: 1.0,
  Tier.give: 0.8,
  Tier.toss: 0.3,
};

class Impact {
  const Impact({required this.kg, required this.co2eKg});

  final double kg;
  final double co2eKg;
}

/// Impact of one item at [tier]. Tossing an item whose rule sends it to
/// household trash anyway ([DisposalRule.divertsFromTrash] false) keeps
/// nothing out of the trash, so it is zero.
Impact impactFor(Tier tier, DisposalRule rule) {
  if (tier == Tier.toss && !rule.divertsFromTrash) {
    return const Impact(kg: 0, co2eKg: 0);
  }
  return Impact(
    kg: rule.kgPerItem,
    co2eKg: rule.co2ePerItem * kTierCo2eFactor[tier]!,
  );
}

const String _giveSubtitle = 'Pass it on to someone who can use it';

/// Returns the ordered options for a scan. An empty list means the app should
/// ask the user to pick a category.
List<ActionOption> decide(ScanResult scan, DisposalRule? rule) {
  if (rule == null ||
      scan.kind == ItemKind.unknown ||
      scan.confidence < kMinConfidence) {
    return const [];
  }

  final toss = ActionOption(
    tier: Tier.toss,
    title: 'Toss',
    subtitle: _firstSentence(rule.guidance),
  );

  switch (scan.kind) {
    case ItemKind.hazardous:
      return [toss];
    case ItemKind.food:
      final days = scan.daysLeft;
      if (days != null && days < 0) return [toss];
      final use = ActionOption(
        tier: Tier.use,
        title: 'Use',
        subtitle: foodUseLabel(days),
      );
      if (days == null || days == 0) return [use, toss];
      return [use, _give(), toss];
    case ItemKind.object:
      final usable = scan.reusable &&
          (scan.condition == Condition.good ||
              scan.condition == Condition.fair);
      if (!usable) return [toss];
      final tip = rule.reuseTip;
      return [
        if (tip != null)
          ActionOption(tier: Tier.use, title: 'Use', subtitle: tip),
        _give(),
        toss,
      ];
    case ItemKind.unknown:
      return const [];
  }
}

ActionOption _give() => const ActionOption(
      tier: Tier.give,
      title: 'Give',
      subtitle: _giveSubtitle,
    );

/// "2 days left", "1 day left", "Use today" or (unknown) "Use it up soon".
/// Shared by the Result option subtitle and the Use screen.
String foodUseLabel(int? days) {
  if (days == null) return 'Use it up soon';
  if (days == 0) return 'Use today';
  return days == 1 ? '1 day left' : '$days days left';
}

String _firstSentence(String text) {
  final trimmed = text.trim();
  final match = RegExp(r'[.!?](?=\s)').firstMatch(trimmed);
  return match == null ? trimmed : trimmed.substring(0, match.end);
}
