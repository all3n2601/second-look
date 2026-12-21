import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/haptics.dart';
import '../../core/units.dart';
import '../../data/settings_repo.dart';
import '../../providers.dart';
import '../../theme/tokens.dart';
import '../../widgets/widgets.dart';
import '../about/about.dart';
import '../scan/scan_screen.dart' show recentScansProvider;
import 'settings_dialogs.dart';

const double _gap = 10;

TextStyle _small({
  Color color = Tokens.muted,
  FontWeight w = FontWeight.w700,
}) => TextStyle(
  fontFamily: Tokens.fontFamily,
  fontWeight: w,
  fontSize: 14,
  height: 1.4,
  color: color,
);

/// A titled group of settings rows with even spacing.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PebbleSectionHeader(title, subtitle: subtitle),
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: _gap),
          children[i],
        ],
      ],
    );
  }
}

/// Account: signed-in email and sign out, or the guest note with a way in.
/// Accounts are optional; guests keep everything on their phone.
class AccountSection extends ConsumerWidget {
  const AccountSection({super.key});

  static const Key signInKey = ValueKey('account-sign-in');
  static const Key signOutKey = ValueKey('account-sign-out');

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final ok = await showConfirmSheet(
      context,
      emoji: '\u{1F44B}',
      title: 'Sign out?',
      body:
          'You can sign back in any time. Your scans and impact stay on '
          'this phone.',
      confirmLabel: 'Sign out',
      cancelLabel: 'Stay signed in',
      destructive: false,
    );
    if (!ok || !context.mounted) return;
    final router = GoRouter.of(context);
    await ref.read(authRepoProvider).signOut();
    await ref.read(onboardedProvider.notifier).clear();
    router.go('/login');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(authRepoProvider);
    final async = ref.watch(authStateProvider);
    final user = async.hasValue ? async.value : repo.currentUser;
    if (user != null) {
      return SettingsGroup(
        title: 'Account',
        children: [
          PebbleCard(
            child: Row(
              children: [
                const PebbleLeading(
                  emoji: '\u{1F642}',
                  tint: Tokens.useTint,
                  ink: Tokens.useInk,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Signed in',
                        style: TextStyle(
                          fontFamily: Tokens.fontFamily,
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                          color: Tokens.ink,
                        ),
                      ),
                      Text(
                        user.email ?? 'Your account',
                        key: const ValueKey('account-email'),
                        style: _small(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          PebbleNavTile(
            key: signOutKey,
            leading: const PebbleLeading(
              emoji: '\u{1F6AA}',
              tint: Tokens.errorTint,
              ink: Tokens.error,
            ),
            title: 'Sign out',
            onTap: () => _signOut(context, ref),
          ),
        ],
      );
    }
    return SettingsGroup(
      title: 'Account',
      children: [
        PebbleCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'You are using Second Look as a guest',
                style: TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                  height: 1.3,
                  color: Tokens.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                repo.available
                    ? 'Everything stays on your phone. An account is optional.'
                    : 'Everything stays on your phone. Accounts are not set up '
                          'in this build.',
                style: _small(),
              ),
              if (repo.available) ...[
                const SizedBox(height: 14),
                PebbleButton(
                  key: signInKey,
                  label: 'Sign in or create account',
                  color: Tokens.give,
                  onPressed: () => context.push('/login?from=settings'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Scanning: AI identify and scan history.
class ScanningSection extends ConsumerWidget {
  const ScanningSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return SettingsGroup(
      title: 'Scanning',
      children: [
        PebbleSwitchTile(
          leading: const PebbleLeading(emoji: '✨'),
          title: 'Identify items with AI',
          subtitle:
              'Sends one small photo to work out what the item is. Off means '
              'you pick from a list and no photo ever leaves your phone.',
          value: s.identifyWithAi,
          onChanged: (v) {
            tapHaptic(ref);
            n.setIdentifyWithAi(v);
          },
        ),
        if (!s.identifyWithAi)
          const PebbleNotice(
            emoji: '🔒',
            tint: Tokens.giveTint,
            ink: Tokens.giveInk,
            text:
                'AI is off. Scan goes straight to the list, and no photo '
                'leaves your phone.',
          ),
        PebbleSwitchTile(
          leading: const PebbleLeading(
            emoji: '🕘',
            tint: Tokens.tossTint,
            ink: Tokens.tossInk,
          ),
          title: 'Save scan history',
          subtitle:
              'Keeps your recent scans on this phone so repeats work '
              'offline. Turn off to stop saving.',
          value: s.saveScanHistory,
          onChanged: (v) {
            tapHaptic(ref);
            n.setSaveScanHistory(v);
          },
        ),
      ],
    );
  }
}

/// Location & search: GPS use and radius.
class LocationSection extends ConsumerWidget {
  const LocationSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return SettingsGroup(
      title: 'Location & search',
      children: [
        PebbleSwitchTile(
          leading: const PebbleLeading(emoji: '📍'),
          title: 'Use my location',
          subtitle: s.useLocation
              ? 'Finds drop-offs and swaps near you.'
              : 'Off. We use a default spot in Boston instead.',
          value: s.useLocation,
          onChanged: (v) {
            tapHaptic(ref);
            n.setUseLocation(v);
          },
        ),
        PebbleCard(
          radius: Tokens.rCard,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const PebbleLeading(
                    emoji: '🧭',
                    tint: Tokens.useTint,
                    ink: Tokens.useInk,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Search radius',
                          style: TextStyle(
                            fontFamily: Tokens.fontFamily,
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                            color: Tokens.ink,
                          ),
                        ),
                        Text(
                          'How far to look for drop-offs and swaps.',
                          style: _small(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final km in kSearchRadiiKm)
                    Semantics(
                      selected: s.searchRadiusKm == km,
                      inMutuallyExclusiveGroup: true,
                      child: PebbleChip(
                        label: formatRadius(km, s.units),
                        selected: s.searchRadiusKm == km,
                        onTap: () {
                          tapHaptic(ref);
                          n.setRadius(km);
                        },
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Units: metric or imperial, with a live example.
class UnitsSection extends ConsumerWidget {
  const UnitsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    return SettingsGroup(
      title: 'Units',
      children: [
        PebbleChoiceTile<DistanceUnit>(
          leading: const PebbleLeading(emoji: '📏'),
          title: 'Distance and weight',
          subtitle:
              'Example: ${formatDistance(1127, s.units)} away, '
              '${formatWeight(2.3, s.units)}.',
          value: s.units,
          options: const [
            PebbleOption(
              value: DistanceUnit.imperial,
              label: 'Imperial',
              semanticLabel: 'Imperial, miles and pounds',
            ),
            PebbleOption(
              value: DistanceUnit.metric,
              label: 'Metric',
              semanticLabel: 'Metric, kilometres and kilograms',
            ),
          ],
          onChanged: (v) {
            tapHaptic(ref);
            ref.read(settingsProvider.notifier).setUnits(v);
          },
        ),
      ],
    );
  }
}

/// Appearance & accessibility.
class AppearanceSection extends ConsumerWidget {
  const AppearanceSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return SettingsGroup(
      title: 'Appearance & accessibility',
      children: [
        PebbleChoiceTile<TextScaleChoice>(
          leading: const PebbleLeading(emoji: '🔤'),
          title: 'Text size',
          subtitle: 'On top of your phone\u2019s own text size.',
          value: s.textScale,
          options: const [
            PebbleOption(value: TextScaleChoice.small, label: 'Small'),
            PebbleOption(value: TextScaleChoice.normal, label: 'Normal'),
            PebbleOption(value: TextScaleChoice.large, label: 'Large'),
          ],
          onChanged: (v) {
            tapHaptic(ref);
            n.setTextScale(v);
          },
        ),
        Container(
          key: const ValueKey('text-size-preview'),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: Tokens.giveTint,
            borderRadius: BorderRadius.circular(Tokens.rCard),
          ),
          child: Semantics(
            label: 'Preview: Batteries go to a drop-off, never the bin.',
            excludeSemantics: true,
            child: const Text(
              'Batteries go to a drop-off, never the bin.',
              style: TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: FontWeight.w800,
                fontSize: 16,
                height: 1.35,
                color: Tokens.giveInk,
              ),
            ),
          ),
        ),
        PebbleChoiceTile<ReduceMotion>(
          leading: const PebbleLeading(
            emoji: '🎞️',
            tint: Tokens.tossTint,
            ink: Tokens.tossInk,
          ),
          title: 'Reduce motion',
          subtitle: switch (s.reduceMotion) {
            ReduceMotion.system => 'Follows your phone\u2019s setting.',
            ReduceMotion.on => 'Animations are kept to a minimum.',
            ReduceMotion.off => 'Animations always play.',
          },
          value: s.reduceMotion,
          options: const [
            PebbleOption(
              value: ReduceMotion.system,
              label: 'System',
              semanticLabel: 'Follow system setting',
            ),
            PebbleOption(
              value: ReduceMotion.on,
              label: 'On',
              semanticLabel: 'Reduce motion on',
            ),
            PebbleOption(
              value: ReduceMotion.off,
              label: 'Off',
              semanticLabel: 'Reduce motion off',
            ),
          ],
          onChanged: (v) {
            tapHaptic(ref);
            n.setReduceMotion(v);
          },
        ),
        PebbleSwitchTile(
          leading: const PebbleLeading(emoji: '📳'),
          title: 'Haptics',
          subtitle: 'A light tap when you press buttons and finish things.',
          value: s.haptics,
          onChanged: (v) {
            // State updates synchronously, so turning on gives a tick and
            // turning off stays silent.
            n.setHaptics(v);
            tapHaptic(ref);
          },
        ),
      ],
    );
  }
}

/// Content: what extra things show up.
class ContentSection extends ConsumerWidget {
  const ContentSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    return SettingsGroup(
      title: 'Content',
      children: [
        PebbleSwitchTile(
          leading: const PebbleLeading(emoji: '🧺'),
          title: 'Show demo listings',
          subtitle: 'Sample swaps so the board is never empty.',
          value: s.showDemoListings,
          onChanged: (v) {
            tapHaptic(ref);
            n.setShowDemoListings(v);
          },
        ),
        PebbleSwitchTile(
          leading: const PebbleLeading(
            emoji: '🌍',
            tint: Tokens.useTint,
            ink: Tokens.useInk,
          ),
          title: 'Show CO\u2082 estimate',
          subtitle: 'Rough climate savings on results and My impact.',
          value: s.showCo2,
          onChanged: (v) {
            tapHaptic(ref);
            n.setShowCo2(v);
          },
        ),
        PebbleSwitchTile(
          leading: const PebbleLeading(
            emoji: '⚠️',
            tint: Tokens.tossTint,
            ink: Tokens.tossInk,
          ),
          title: 'Extra safety reminders',
          subtitle: 'Optional tips, like taping battery terminals.',
          value: s.showHazardNudges,
          onChanged: (v) {
            tapHaptic(ref);
            n.setShowHazardNudges(v);
          },
        ),
        const PebbleNotice(
          emoji: '🚫',
          text:
              'The \u201CDon\u2019t put it in the bin\u201D warning for '
              'hazardous items always shows, whatever you pick here.',
        ),
      ],
    );
  }
}

/// Privacy & data.
class PrivacySection extends ConsumerWidget {
  const PrivacySection({super.key});

  Future<void> _clearHistory(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showConfirmSheet(
      context,
      emoji: '🕘',
      title: 'Clear scan history?',
      body:
          'This deletes the scans saved on this phone. Repeat scans will '
          'need the internet again. Your impact stays as it is.',
      confirmLabel: 'Clear history',
    );
    if (!ok) return;
    try {
      await ref.read(scanCacheProvider).clear();
      ref.invalidate(recentScansProvider);
      showSettingsToast(messenger, 'Scan history cleared.');
    } catch (_) {
      showSettingsToast(
        messenger,
        'Could not clear the history. Try again.',
        error: true,
      );
    }
  }

  Future<void> _resetImpact(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showConfirmSheet(
      context,
      emoji: '🌱',
      title: 'Reset my impact?',
      body:
          'This erases everything counted on My impact: your items, weight '
          'and CO\u2082 saved. It cannot be undone.',
      confirmLabel: 'Reset my impact',
    );
    if (!ok) return;
    try {
      await ref.read(diversionRepoProvider).clearAll();
      ref.invalidate(diversionSummaryProvider);
      showSettingsToast(messenger, 'Your impact is back to zero.');
    } catch (_) {
      showSettingsToast(
        messenger,
        'Could not reset your impact. Try again.',
        error: true,
      );
    }
  }

  Future<void> _resetSettings(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showConfirmSheet(
      context,
      emoji: '↩️',
      title: 'Reset all settings?',
      body:
          'Every setting goes back to how it was when you first opened the '
          'app. Your scans and impact are not touched.',
      confirmLabel: 'Reset settings',
      cancelLabel: 'Cancel',
      destructive: false,
    );
    if (!ok) return;
    ref.read(settingsProvider.notifier).resetAll();
    showSettingsToast(messenger, 'Settings are back to the defaults.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SettingsGroup(
      title: 'Privacy & data',
      subtitle: 'Your data stays on your phone unless it is listed here.',
      children: [
        PebbleCard(
          radius: Tokens.rCard,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Text(
                'What leaves your phone',
                style: TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                  color: Tokens.ink,
                ),
              ),
              SizedBox(height: 12),
              _LeavesRow(
                emoji: '📷',
                title: 'Your photo, only to identify',
                body:
                    'Shrunk to 1024 px with location data (EXIF) removed, and '
                    'sent only to identify the item. Never with AI off.',
              ),
              _LeavesRow(
                emoji: '📍',
                title: 'An approximate location',
                body:
                    'Searches and listings use a spot rounded to about '
                    '100 m, never your exact position.',
              ),
              _LeavesRow(
                emoji: '🚫',
                title: 'Nothing else',
                body: 'No account, no contacts, no advertising.',
              ),
            ],
          ),
        ),
        PebbleNavTile(
          leading: const PebbleLeading(
            emoji: '🕘',
            tint: Tokens.tossTint,
            ink: Tokens.tossInk,
          ),
          title: 'Clear scan history',
          subtitle: 'Delete the scans saved on this phone.',
          onTap: () => _clearHistory(context, ref),
        ),
        PebbleNavTile(
          leading: const PebbleLeading(
            emoji: '🌱',
            tint: Tokens.errorTint,
            ink: Tokens.error,
          ),
          destructive: true,
          title: 'Reset my impact',
          subtitle: 'Erase the totals on My impact.',
          onTap: () => _resetImpact(context, ref),
        ),
        PebbleNavTile(
          leading: const PebbleLeading(emoji: '↩️'),
          title: 'Reset all settings',
          subtitle: 'Back to the first-run defaults.',
          onTap: () => _resetSettings(context, ref),
        ),
      ],
    );
  }
}

class _LeavesRow extends StatelessWidget {
  const _LeavesRow({
    required this.emoji,
    required this.title,
    required this.body,
  });

  final String emoji;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Text(
              emoji,
              style: const TextStyle(fontSize: 20, height: 1.3),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: _small(color: Tokens.ink, w: FontWeight.w900),
                ),
                Text(body, style: _small()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// About: sheet, licences and version.
class AboutSection extends StatelessWidget {
  const AboutSection({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsGroup(
      title: 'About',
      children: [
        PebbleNavTile(
          leading: const PebbleLeading(emoji: '👀'),
          title: 'About Second Look',
          trailingText: kAppVersion,
          onTap: () => showAboutSheet(context),
        ),
        PebbleNavTile(
          leading: const PebbleLeading(
            emoji: '📜',
            tint: Tokens.tossTint,
            ink: Tokens.tossInk,
          ),
          title: 'Open-source licences',
          onTap: () => showAbout(context),
        ),
      ],
    );
  }
}
