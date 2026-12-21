import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/disposal_rules.dart';
import '../../core/haptics.dart';
import '../../core/models.dart';
import '../../core/units.dart' as units;
import '../../providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/widgets.dart';
import '../shared/log_diversion.dart';

const String kTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const String kUserAgentPackage = 'edu.northeastern.secondlook';
const int kMaxDropOffs = 5;

/// How far the white sheet overlaps the bottom of the map.
const double _sheetOverlap = 30;

/// Builds the map's tile provider. A factory (not an instance) because
/// `TileLayer` disposes its provider with the layer. Tests override this with
/// a provider that never touches the network.
final tileProviderFactoryProvider = Provider<TileProvider Function()>(
  (ref) =>
      () => NetworkTileProvider(),
);

/// Opens a URL outside the app; true when it was handed off, false when the
/// platform could not open it. Tests override this to record the Uri.
final urlLauncherProvider = Provider<Future<bool> Function(Uri)>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);

/// Maps deep link to [lat],[lng]: Apple Maps on iOS, Google Maps elsewhere.
Uri directionsUri(double lat, double lng) {
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    return Uri.parse('https://maps.apple.com/?daddr=$lat,$lng');
  }
  return Uri.parse(
    'https://www.google.com/maps/dir/?api=1&destination=$lat,$lng',
  );
}

const double _metersPerMile = 1609.344;
const double _feetPerMeter = 3.28084;

/// Legacy imperial-only formatter still used by the Give screen: "0.4 mi", or
/// whole feet under a tenth of a mile. Negative input is clamped to zero
/// ("0 ft"); NaN or infinity (no usable distance) gives "—". New code should
/// use `formatDistance` from core/units.dart, which honours the unit setting.
String formatDistance(double meters) {
  if (!meters.isFinite) return '—';
  if (meters < 0) meters = 0;
  final miles = meters / _metersPerMile;
  if (miles < 0.1) return '${(meters * _feetPerMeter).round()} ft';
  return '${miles.toStringAsFixed(1)} mi';
}

/// Where the user is (or the fallback) and the nearest places for [ruleId].
class TossPlaces {
  const TossPlaces({
    required this.location,
    required this.dropOffs,
    this.radiusKm = 10,
  });

  final UserLocation location;
  final List<DropOff> dropOffs;

  /// The search radius the places were looked up with.
  final double radiusKm;
}

final tossPlacesProvider = FutureProvider.autoDispose
    .family<TossPlaces, String>((ref, ruleId) async {
      final location = await ref.watch(locationProvider.future);
      final repo = await ref.watch(dropOffRepoProvider.future);
      // dropOffRepoProvider already rebuilds when the radius changes; reading
      // it here also records the radius the places were found with.
      final radiusKm = ref.watch(
        settingsProvider.select((s) => s.searchRadiusKm),
      );
      final found = await repo.nearest(
        ruleId,
        location.point.latitude,
        location.point.longitude,
        limit: kMaxDropOffs,
      );
      final sorted = [...found]
        ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
      return TossPlaces(
        location: location,
        dropOffs: sorted.take(kMaxDropOffs).toList(),
        radiusKm: radiusKm,
      );
    });

/// Splits [text] into its first sentence and the rest. Abbreviations such as
/// "e.g." and "U.S." do not end a sentence. With no second sentence, [rest]
/// is empty.
({String first, String rest}) splitFirstSentence(String text) {
  final t = text.trim();
  final ends = RegExp(r'''[.!?]["')\]]?(?=\s+["'(\[]?[A-Z0-9])''');
  const abbreviations = {
    'e.g',
    'i.e',
    'vs',
    'st',
    'no',
    'dr',
    'mr',
    'mrs',
    'ms',
    'u.s',
    'approx',
    'jan',
    'feb',
    'mar',
    'apr',
    'jun',
    'jul',
    'aug',
    'sep',
    'sept',
    'oct',
    'nov',
    'dec',
  };
  for (final m in ends.allMatches(t)) {
    if (t[m.start] == '.') {
      var from = m.start;
      while (from > 0 && !RegExp(r'\s').hasMatch(t[from - 1])) {
        from--;
      }
      final word = t
          .substring(from, m.start)
          .replaceAll(RegExp(r'^[("\[]+'), '');
      if (word.length == 1 || abbreviations.contains(word.toLowerCase())) {
        continue;
      }
    }
    return (
      first: t.substring(0, m.end).trim(),
      rest: t.substring(m.end).trim(),
    );
  }
  return (first: t, rest: '');
}

class TossScreen extends ConsumerWidget {
  const TossScreen({super.key, required this.ruleId, this.onDone});

  final String ruleId;

  /// Called by "I dropped it off" / "I sorted it". Defaults to logging a TOSS
  /// diversion for [ruleId]; tests inject their own.
  final Future<void> Function()? onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(ruleBookProvider);
    return rules.when(
      loading: () => const ScreenFrame(
        title: '',
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => const _UnknownRule(),
      data: (book) {
        final rule = book.byId(ruleId);
        if (rule == null) return const _UnknownRule();
        final hazardous = rule.kind == ItemKind.hazardous;
        final hasDropOff = rule.osmFilter.isNotEmpty;
        // Trash-bound items (the guidance itself says household trash) are
        // not a diversion: nothing is logged and no toast says "done".
        final Widget footer = !rule.divertsFromTrash
            ? const MarkDoneButton(
                onDone: null,
                label: 'Got it',
                tier: null,
                showToast: false,
              )
            : MarkDoneButton(
                onDone: onDone ?? logDiversionFor(ref, Tier.toss, rule.id),
                label: hasDropOff ? 'I dropped it off' : 'I sorted it',
                quiet: hazardous,
              );
        if (hasDropOff) {
          return _DropOffLayout(rule: rule, footer: footer);
        }
        return _HomeLayout(rule: rule, footer: footer);
      },
    );
  }
}

/// Leaves the screen like Result does: pop when there is history, otherwise go
/// to the scan tab. Without a router (plain Navigator, as in tests) it pops the
/// current route if it can.
void leaveToss(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null) {
    Navigator.of(context).maybePop();
  } else if (router.canPop()) {
    router.pop();
  } else {
    router.go('/scan');
  }
}

/// After a successful completion button: go to the Scan tab root so the item's
/// other options cannot be logged a second time from Result. Without a router
/// (plain Navigator, as in tests) it pops the current route if it can.
void leaveToScan(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null) {
    Navigator.of(context).maybePop();
  } else {
    router.go('/scan');
  }
}

/// Pebble page with a round back button, optional [title] and sticky
/// [footer]. [child] manages its own scrolling.
class ScreenFrame extends StatelessWidget {
  const ScreenFrame({
    super.key,
    required this.title,
    required this.child,
    this.footer,
  });

  final String title;
  final Widget child;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return PebbleScaffold(
      title: title.isEmpty ? null : title,
      showBack: true,
      onBack: () => leaveToss(context),
      bottom: footer,
      scroll: false,
      padding: EdgeInsets.zero,
      body: child,
    );
  }
}

class _UnknownRule extends StatelessWidget {
  const _UnknownRule();

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: '',
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            "We don't have rules for this item yet",
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w800,
              fontSize: 18,
              height: 1.3,
              color: Tokens.ink,
            ),
          ),
        ),
      ),
    );
  }
}

/// The screen's one completion button. Runs [onDone], confirms with a toast
/// that repeats [label] ("Mark done" keeps its old "Marked done"), then goes
/// to the Scan root. [tier] null gives a neutral ink button.
class MarkDoneButton extends ConsumerStatefulWidget {
  const MarkDoneButton({
    super.key,
    required this.onDone,
    this.label = 'Mark done',
    this.showToast = true,
    this.tier = Tier.toss,
    this.quiet = false,
  });

  final Future<void> Function()? onDone;

  /// Button text ("Got it" for items that are not a diversion).
  final String label;

  /// Whether a successful press shows the confirmation toast. Failures always
  /// show their error toast.
  final bool showToast;

  /// Colour of the button; null for a neutral one.
  final Tier? tier;

  /// True for hazardous items: a plain tap haptic, no success buzz.
  final bool quiet;

  @override
  ConsumerState<MarkDoneButton> createState() => _MarkDoneButtonState();
}

class _MarkDoneButtonState extends ConsumerState<MarkDoneButton> {
  bool _busy = false;

  String get _confirmation =>
      widget.label == 'Mark done' ? 'Marked done' : widget.label;

  Future<void> _press() async {
    if (_busy) return;
    tapHaptic(ref);
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    var message = _confirmation;
    var ok = true;
    try {
      await widget.onDone?.call();
    } catch (_) {
      ok = false;
      message = "Couldn't save that. Try again.";
    }
    if (!ok || widget.showToast) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
    // The user may have left (Back) while onDone ran: then there is nothing
    // to leave, and popping would remove the screen underneath.
    if (!mounted) return;
    if (ok) {
      if (!widget.quiet && widget.showToast) successHaptic(ref);
      leaveToScan(context);
    } else {
      warnHaptic(ref);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return PebbleButton(
      label: widget.label,
      tier: widget.tier,
      loading: _busy,
      onPressed: _press,
    );
  }
}

// --- Layout 1: a drop-off search (map on top, white sheet below) -------------

class _DropOffLayout extends ConsumerStatefulWidget {
  const _DropOffLayout({required this.rule, required this.footer});

  final DisposalRule rule;
  final Widget footer;

  @override
  ConsumerState<_DropOffLayout> createState() => _DropOffLayoutState();
}

class _DropOffLayoutState extends ConsumerState<_DropOffLayout> {
  int _selected = 0;

  void _select(int i) {
    tapHaptic(ref);
    setState(() => _selected = i);
  }

  @override
  Widget build(BuildContext context) {
    final rule = widget.rule;
    final settings = ref.watch(settingsProvider);
    // No drop-off concept is handled by _HomeLayout; here a search always runs.
    final places = ref.watch(tossPlacesProvider(rule.id));
    final data = places.asData?.value;
    final dropOffs = data?.dropOffs ?? const <DropOff>[];
    final selected = dropOffs.isEmpty
        ? 0
        : math.min(_selected, dropOffs.length - 1);

    return Scaffold(
      backgroundColor: Tokens.bg,
      bottomNavigationBar: Container(
        color: Tokens.surface,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Tokens.pagePad,
              6,
              Tokens.pagePad,
              12,
            ),
            // A Column hands the button unbounded height so it keeps its own.
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [widget.footer],
            ),
          ),
        ),
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final mapH = (box.maxHeight * 0.4).clamp(150.0, 340.0);
          final top = MediaQuery.paddingOf(context).top;
          final radiusLabel =
              'Within ${units.formatRadius(settings.searchRadiusKm, settings.units)}';
          return Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: mapH + _sheetOverlap,
                child: dropOffs.isEmpty
                    ? _MapPlaceholder(emoji: _pinEmoji(rule))
                    : ExcludeSemantics(
                        // Decorative: the sheet carries the same information.
                        child: _TossMap(
                          location: data!.location,
                          dropOffs: dropOffs,
                          emoji: _pinEmoji(rule),
                          selected: selected,
                          onSelect: _select,
                          topInset: top,
                        ),
                      ),
              ),
              Positioned(
                top: top + 10,
                left: Tokens.pagePad,
                child: PebbleBackButton(onPressed: () => leaveToss(context)),
              ),
              Positioned(
                top: top + 16,
                right: Tokens.pagePad,
                child: PebbleChip(
                  label: radiusLabel,
                  icon: Icons.radar_rounded,
                  ink: Tokens.ink,
                ),
              ),
              Positioned(
                top: mapH,
                left: 0,
                right: 0,
                bottom: 0,
                child: _Sheet(
                  child: _SheetContent(
                    rule: rule,
                    places: places,
                    selected: selected,
                    onSelect: _select,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

String _pinEmoji(DisposalRule rule) => rule.emoji.isEmpty ? '📍' : rule.emoji;

/// White bottom sheet with rounded top corners.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Tokens.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Tokens.rSheet),
        ),
        boxShadow: Tokens.shadow(
          const Color(0xFF2846A0),
          blur: 30,
          dy: -8,
          alpha: 0.14,
        ),
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Tokens.rSheet),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            Tokens.pagePad,
            22,
            Tokens.pagePad,
            16,
          ),
          child: child,
        ),
      ),
    );
  }
}

class _SheetContent extends ConsumerWidget {
  const _SheetContent({
    required this.rule,
    required this.places,
    required this.selected,
    required this.onSelect,
  });

  final DisposalRule rule;
  final AsyncValue<TossPlaces> places;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final hazardous = rule.kind == ItemKind.hazardous;
    final radius = units.formatRadius(settings.searchRadiusKm, settings.units);

    final List<Widget> body = places.when(
      loading: () => const [LoadingRow()],
      error: (_, _) => [_EmptyBlock(rule: rule, radius: radius)],
      data: (data) => [
        if (data.location.isFallback) ...[
          const InfoBanner(
            text: 'Showing places near Northeastern. Location is off.',
          ),
          const SizedBox(height: 12),
        ],
        if (data.dropOffs.isEmpty)
          _EmptyBlock(rule: rule, radius: radius)
        else ...[
          if (rule.nearbyCaveat != null) ...[
            InfoBanner(
              key: const ValueKey('toss-caveat'),
              text: rule.nearbyCaveat!,
            ),
            const SizedBox(height: 12),
          ],
          _NearestCard(
            dropOff: data.dropOffs[selected],
            isNearest: selected == 0,
          ),
          if (data.dropOffs.length > 1) ...[
            PebbleSectionHeader(
              'Also nearby',
              padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
            ),
            _AlsoNearby(
              dropOffs: data.dropOffs,
              selected: selected,
              onSelect: onSelect,
            ),
          ],
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _NameHeader(rule: rule),
        if (hazardous) ...[
          const SizedBox(height: 14),
          _HazardCard(rule: rule, nudge: settings.showHazardNudges),
        ],
        const SizedBox(height: 16),
        ...body,
        const SizedBox(height: 18),
        _GuidanceBlock(
          heading: 'Good to know',
          emoji: '💡',
          guidance: rule.guidance,
          boxed: true,
        ),
      ],
    );
  }
}

class _NameHeader extends StatelessWidget {
  const _NameHeader({required this.rule});

  final DisposalRule rule;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Medallion.tier(tier: Tier.toss, emoji: _pinEmoji(rule), size: 52),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  rule.name,
                  style: const TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w900,
                    fontSize: 22,
                    height: 1.15,
                    color: Tokens.ink,
                  ),
                ),
              ),
              if (rule.headline.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    rule.headline,
                    style: const TextStyle(
                      fontFamily: Tokens.fontFamily,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      height: 1.35,
                      color: Tokens.muted,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "Don't put it in the bin" (always, hazardous rules only) plus the rule's
/// extra reminder when the setting allows it.
class _HazardCard extends StatelessWidget {
  const _HazardCard({required this.rule, required this.nudge});

  final DisposalRule rule;
  final bool nudge;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Tokens.tossTint,
        borderRadius: BorderRadius.circular(Tokens.rCard),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('⚠️', style: TextStyle(fontSize: 20, height: 1.2)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Don't put it in the bin",
                  style: TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                    height: 1.25,
                    color: Tokens.onToss,
                  ),
                ),
                if (nudge && rule.hazard.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      rule.hazard,
                      style: const TextStyle(
                        fontFamily: Tokens.fontFamily,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        height: 1.4,
                        color: Tokens.tossInk,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NearestCard extends ConsumerWidget {
  const _NearestCard({required this.dropOff, required this.isNearest});

  final DropOff dropOff;
  final bool isNearest;

  String get _subtitle {
    final address = dropOff.address;
    if (address != null && address.trim().isNotEmpty) return address;
    final host = Uri.tryParse(dropOff.source)?.host ?? '';
    return host.isNotEmpty ? host : dropOff.source;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(settingsProvider.select((s) => s.units));
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Tokens.bg,
        borderRadius: BorderRadius.circular(Tokens.rCardLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isNearest ? 'Nearest drop-off' : 'Drop-off',
                      style: const TextStyle(
                        fontFamily: Tokens.fontFamily,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: Tokens.tossInk,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      dropOff.name,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: Tokens.fontFamily,
                        fontWeight: FontWeight.w900,
                        fontSize: 19,
                        height: 1.2,
                        color: Tokens.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _subtitle,
                      maxLines: 2,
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
              const SizedBox(width: 12),
              Text(
                units.formatDistance(dropOff.distanceMeters, u),
                style: const TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w900,
                  fontSize: 22,
                  height: 1.1,
                  color: Tokens.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          PebbleButton(
            label: 'Directions',
            semanticLabel: 'Directions to ${dropOff.name}',
            tier: Tier.toss,
            icon: Icons.directions_rounded,
            onPressed: () {
              tapHaptic(ref);
              openExternalLink(
                ref,
                context,
                directionsUri(dropOff.lat, dropOff.lng),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// A row of the other drop-offs; tapping one makes it the featured place.
class _AlsoNearby extends ConsumerWidget {
  const _AlsoNearby({
    required this.dropOffs,
    required this.selected,
    required this.onSelect,
  });

  final List<DropOff> dropOffs;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(settingsProvider.select((s) => s.units));
    final items = [
      for (var i = 0; i < dropOffs.length; i++)
        if (i != selected) i,
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final i in items) ...[
            SizedBox(
              width: 168,
              child: PebbleCard(
                color: Tokens.bg,
                shadow: false,
                radius: Tokens.rCard,
                padding: const EdgeInsets.all(14),
                onTap: () => onSelect(i),
                semanticLabel:
                    'Show ${dropOffs[i].name}, '
                    '${units.formatDistance(dropOffs[i].distanceMeters, u)}',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dropOffs[i].name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: Tokens.fontFamily,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        height: 1.25,
                        color: Tokens.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      units.formatDistance(dropOffs[i].distanceMeters, u),
                      style: const TextStyle(
                        fontFamily: Tokens.fontFamily,
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        color: Tokens.tossInk,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (i != items.last) const SizedBox(width: 10),
          ],
        ],
      ),
    );
  }
}

/// Heading, first sentence of [guidance] and an expandable "More details".
class _GuidanceBlock extends ConsumerStatefulWidget {
  const _GuidanceBlock({
    required this.heading,
    required this.guidance,
    this.emoji,
    this.boxed = false,
    this.muted = false,
  });

  final String heading;
  final String guidance;
  final String? emoji;

  /// Draws it on a pale rounded box (for use on the white sheet).
  final bool boxed;

  /// Calmer text colour for the trash-is-fine card.
  final bool muted;

  @override
  ConsumerState<_GuidanceBlock> createState() => _GuidanceBlockState();
}

class _GuidanceBlockState extends ConsumerState<_GuidanceBlock> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final tip = splitFirstSentence(widget.guidance);
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (widget.emoji != null) ...[
              Text(widget.emoji!, style: const TextStyle(fontSize: 18)),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  widget.heading,
                  style: const TextStyle(
                    fontFamily: Tokens.fontFamily,
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                    height: 1.25,
                    color: Tokens.ink,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          tip.first,
          style: TextStyle(
            fontFamily: Tokens.fontFamily,
            fontWeight: FontWeight.w700,
            fontSize: 15,
            height: 1.45,
            color: widget.muted ? Tokens.muted : Tokens.ink,
          ),
        ),
        if (tip.rest.isNotEmpty) ...[
          AnimatedSize(
            duration: motionDuration(
              context,
              const Duration(milliseconds: 180),
            ),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: _open
                ? Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      tip.rest,
                      style: const TextStyle(
                        fontFamily: Tokens.fontFamily,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        height: 1.5,
                        color: Tokens.muted,
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: PressScale(
              onTap: () {
                tapHaptic(ref);
                setState(() => _open = !_open);
              },
              semanticLabel: _open ? 'Hide details' : 'More details',
              excludeSemantics: true,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: Tokens.minTap),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _open ? 'Hide details' : 'More details',
                      style: const TextStyle(
                        fontFamily: Tokens.fontFamily,
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        color: Tokens.tossInk,
                      ),
                    ),
                    Icon(
                      _open
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: Tokens.tossInk,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
    if (!widget.boxed) return column;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
      decoration: BoxDecoration(
        color: Tokens.tossTint,
        borderRadius: BorderRadius.circular(Tokens.rCardLg),
      ),
      child: column,
    );
  }
}

// --- Shared pieces -----------------------------------------------------------

class LoadingRow extends StatelessWidget {
  const LoadingRow({super.key, this.label = 'Finding places near you'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: Tokens.toss,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              label,
              style: const TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: FontWeight.w700,
                fontSize: 15,
                color: Tokens.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Soft pale-blue note with a place icon (location caveats, fallback notice).
class InfoBanner extends StatelessWidget {
  const InfoBanner({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return PebbleNotice(
      text: text,
      icon: Icons.place_outlined,
      tint: Tokens.bg,
      ink: Tokens.ink,
    );
  }
}

Future<void> openExternalLink(
  WidgetRef ref,
  BuildContext context,
  Uri? uri,
) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    // A null Uri (unparseable source) counts as a launch failure.
    if (uri != null) opened = await ref.read(urlLauncherProvider)(uri);
  } catch (_) {
    opened = false;
  }
  if (!opened) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text("Couldn't open that link")));
  }
}

/// Empty / error state: the rule's caveat (it still applies when searching
/// the city site by hand) above the "nothing nearby" card. The caveat wraps
/// rather than truncating so no text is hidden.
class _EmptyBlock extends ConsumerWidget {
  const _EmptyBlock({required this.rule, required this.radius});

  final DisposalRule rule;
  final String radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rule.nearbyCaveat != null) ...[
          InfoBanner(
            key: const ValueKey('toss-caveat'),
            text: rule.nearbyCaveat!,
          ),
          const SizedBox(height: 12),
        ],
        Container(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
          decoration: BoxDecoration(
            color: Tokens.bg,
            borderRadius: BorderRadius.circular(Tokens.rCardLg),
          ),
          child: Column(
            children: [
              const Text(
                'No drop-off found nearby',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w900,
                  fontSize: 19,
                  height: 1.25,
                  color: Tokens.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'We looked within $radius.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: Tokens.tossInk,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                "Check your city's waste site for collection days and locations.",
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  height: 1.4,
                  color: Tokens.muted,
                ),
              ),
              const SizedBox(height: 16),
              PebbleButton(
                label: 'Open city waste site',
                style: PebbleButtonStyle.outline,
                tier: Tier.toss,
                expand: false,
                onPressed: () {
                  tapHaptic(ref);
                  openExternalLink(ref, context, Uri.tryParse(rule.source));
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// --- Layouts 2 and 3: no drop-off search (sort at home / trash is fine) ------

class _HomeLayout extends ConsumerWidget {
  const _HomeLayout({required this.rule, required this.footer});

  final DisposalRule rule;
  final Widget footer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final hazardous = rule.kind == ItemKind.hazardous;
    final trashIsFine = !rule.divertsFromTrash;

    final Widget card = PebbleCard(
      radius: Tokens.rHero,
      padding: const EdgeInsets.all(22),
      child: _GuidanceBlock(
        heading: trashIsFine
            ? 'This one can go in the trash'
            : 'How to sort it at home',
        guidance: rule.guidance,
        muted: trashIsFine,
      ),
    );

    return PebbleScaffold(
      title: rule.name,
      showBack: true,
      onBack: () => leaveToss(context),
      bottom: footer,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 18),
          Center(
            child: trashIsFine
                ? Medallion(
                    emoji: _pinEmoji(rule),
                    size: 112,
                    tint: Tokens.track,
                    shadowColor: Tokens.muted,
                  )
                : Medallion.tier(
                    tier: Tier.toss,
                    emoji: _pinEmoji(rule),
                    size: 112,
                  ),
          ),
          if (rule.headline.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              rule.headline,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: FontWeight.w900,
                fontSize: 21,
                height: 1.25,
                color: Tokens.ink,
              ),
            ),
          ],
          if (hazardous) ...[
            const SizedBox(height: 18),
            _HazardCard(rule: rule, nudge: settings.showHazardNudges),
          ],
          const SizedBox(height: 22),
          card,
        ],
      ),
    );
  }
}

// --- Map ---------------------------------------------------------------------

/// What fills the top of the screen when there is no map to show (loading, no
/// places found): a calm tinted panel with the item's emoji.
class _MapPlaceholder extends StatelessWidget {
  const _MapPlaceholder({required this.emoji});

  final String emoji;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Tokens.track,
      alignment: Alignment.topCenter,
      padding: EdgeInsets.only(
        top: MediaQuery.paddingOf(context).top + 52,
        bottom: _sheetOverlap,
      ),
      child: Medallion.tier(tier: Tier.toss, emoji: emoji, size: 84),
    );
  }
}

class _TossMap extends ConsumerStatefulWidget {
  const _TossMap({
    required this.location,
    required this.dropOffs,
    required this.emoji,
    required this.selected,
    required this.onSelect,
    required this.topInset,
  });

  final UserLocation location;
  final List<DropOff> dropOffs;
  final String emoji;
  final int selected;
  final ValueChanged<int> onSelect;
  final double topInset;

  @override
  ConsumerState<_TossMap> createState() => _TossMapState();
}

class _TossMapState extends ConsumerState<_TossMap> {
  late final TileProvider _tiles = ref.read(tileProviderFactoryProvider)();

  @override
  Widget build(BuildContext context) {
    final user = widget.location.point;
    final shown = widget.dropOffs.take(kMaxDropOffs).toList();
    final points = <LatLng>[user, for (final d in shown) LatLng(d.lat, d.lng)];
    final spread = points.any(
      (p) => p.latitude != user.latitude || p.longitude != user.longitude,
    );
    // The selected pin is drawn last so it sits on top.
    final order = [
      for (var i = 0; i < shown.length; i++)
        if (i != widget.selected) i,
      if (widget.selected < shown.length) widget.selected,
    ];

    return FlutterMap(
      options: MapOptions(
        initialCenter: user,
        initialZoom: 14,
        initialCameraFit: spread
            ? CameraFit.coordinates(
                coordinates: points,
                padding: EdgeInsets.fromLTRB(
                  44,
                  widget.topInset + 76,
                  44,
                  _sheetOverlap + 44,
                ),
                maxZoom: 16,
              )
            : null,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.none,
        ),
        backgroundColor: Tokens.track,
      ),
      children: [
        TileLayer(
          urlTemplate: kTileUrl,
          userAgentPackageName: kUserAgentPackage,
          tileProvider: _tiles,
        ),
        MarkerLayer(
          markers: [
            Marker(
              point: user,
              width: 32,
              height: 32,
              child: const _YouPin(key: ValueKey('toss-you')),
            ),
            for (final i in order)
              Marker(
                point: LatLng(shown[i].lat, shown[i].lng),
                width: 56,
                height: 56,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onSelect(i),
                  child: _DropPin(
                    key: const ValueKey('toss-pin'),
                    emoji: widget.emoji,
                    selected: i == widget.selected,
                  ),
                ),
              ),
          ],
        ),
        // Kept small and unscaled (it is a legal credit, not content) and
        // lifted above the sheet's overlap.
        Padding(
          padding: const EdgeInsets.only(bottom: _sheetOverlap),
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.noScaling),
            child: DefaultTextStyle.merge(
              style: const TextStyle(
                fontFamily: Tokens.fontFamily,
                fontWeight: FontWeight.w600,
                fontSize: 11,
                color: Tokens.ink,
              ),
              child: SimpleAttributionWidget(
                source: const Text(
                  'OpenStreetMap contributors',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                backgroundColor: Tokens.surface.withValues(alpha: 0.8),
                alignment: Alignment.bottomLeft,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Rounded square pin with the item's emoji; the selected one is larger and
/// filled amber.
class _DropPin extends StatelessWidget {
  const _DropPin({super.key, required this.emoji, required this.selected});

  final String emoji;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final size = selected ? 50.0 : 40.0;
    return Center(
      child: AnimatedContainer(
        duration: motionDuration(context, const Duration(milliseconds: 140)),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? Tokens.toss : Tokens.surface,
          borderRadius: BorderRadius.circular(size * 0.34),
          border: Border.all(
            color: selected ? Tokens.surface : Tokens.toss,
            width: selected ? 3 : 2.5,
          ),
          boxShadow: Tokens.shadow(Tokens.toss, blur: 12, dy: 5, alpha: 0.45),
        ),
        child: Text(emoji, style: TextStyle(fontSize: selected ? 24 : 19)),
      ),
    );
  }
}

class _YouPin extends StatelessWidget {
  const _YouPin({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          color: Tokens.give,
          shape: BoxShape.circle,
          border: Border.all(color: Tokens.surface, width: 3),
          boxShadow: Tokens.shadow(Tokens.give, blur: 10, dy: 3, alpha: 0.5),
        ),
      ),
    );
  }
}
