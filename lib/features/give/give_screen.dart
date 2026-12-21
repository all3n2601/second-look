import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/haptics.dart';
import '../../core/models.dart';
import '../../core/units.dart';
import '../../data/dropoff_repo.dart';
import '../../data/listing_repo.dart';
import '../../providers.dart';
import '../../theme/tokens.dart';
import '../../widgets/widgets.dart';
import '../shared/log_diversion.dart';
import '../toss/toss_screen.dart' show directionsUri, urlLauncherProvider;
import 'list_item_screen.dart';

const String kPantryNote =
    'Pantries usually take sealed, unexpired food. Check with them before '
    'dropping off fresh produce.';

/// Where the user is and the open listings of one category near them.
class GiveNearby {
  const GiveNearby({required this.location, required this.listings});

  final UserLocation location;
  final List<Listing> listings;
}

final giveNearbyProvider = FutureProvider.autoDispose
    .family<GiveNearby, String>((ref, categoryId) async {
      final location = await ref.watch(locationProvider.future);
      final listings = await ref
          .watch(listingRepoProvider)
          .nearby(
            categoryId: categoryId,
            lat: location.point.latitude,
            lng: location.point.longitude,
          );
      return GiveNearby(location: location, listings: listings);
    });

/// Where the user is and the nearest food pantry (null when none was found).
class GivePantry {
  const GivePantry({required this.location, required this.pantry});

  final UserLocation location;
  final DropOff? pantry;
}

final givePantryProvider = FutureProvider.autoDispose<GivePantry>((ref) async {
  final location = await ref.watch(locationProvider.future);
  final repo = await ref.watch(dropOffRepoProvider.future);
  final found = await repo.nearest(
    kPantryKey,
    location.point.latitude,
    location.point.longitude,
    limit: 1,
  );
  final sorted = [...found]
    ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
  return GivePantry(
    location: location,
    pantry: sorted.isEmpty ? null : sorted.first,
  );
});

class GiveScreen extends ConsumerWidget {
  const GiveScreen({super.key, required this.scan, this.onDone});

  final ScanResult scan;

  /// Called by "I gave it away" on the food view. Defaults to logging a GIVE
  /// diversion for [scan]'s category; tests inject their own.
  final Future<void> Function()? onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final food = scan.kind == ItemKind.food;
    return food
        ? PebbleScaffold(
            title: 'Give',
            showBack: true,
            scroll: false,
            padding: EdgeInsets.zero,
            bottom: _GaveItAwayButton(
              onDone:
                  onDone ?? logDiversionFor(ref, Tier.give, scan.categoryId),
            ),
            body: _FoodBody(scan: scan),
          )
        : _ObjectGive(scan: scan);
  }
}

String? _daysLeftText(int? days) {
  if (days == null) return null;
  if (days < 0) return 'Past its date';
  if (days == 0) return 'Use today';
  return days == 1 ? '1 day left' : '$days days left';
}

/// The category emoji for [categoryId] (a box when the rules are not loaded).
String _emojiFor(WidgetRef ref, String categoryId) {
  final emoji = ref.watch(ruleBookProvider).value?.byId(categoryId)?.emoji;
  return (emoji == null || emoji.isEmpty) ? '📦' : emoji;
}

const EdgeInsets _listPad = EdgeInsets.fromLTRB(
  Tokens.pagePad,
  8,
  Tokens.pagePad,
  16,
);

/// Opens [uri] through the injectable launcher; a failure is said in words.
Future<void> _openLink(WidgetRef ref, BuildContext context, Uri? uri) async {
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

/// Leaves for the Scan tab root so the item's other options cannot be logged
/// a second time from Result. Without a router (plain Navigator, as in tests)
/// it pops the current route if it can.
void _leaveToScan(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null) {
    Navigator.of(context).maybePop();
  } else {
    router.go('/scan');
  }
}

/// Pinned completion button of the food view: runs [onDone], says what
/// happened, then leaves for the Scan tab. A failed save stays on screen.
class _GaveItAwayButton extends ConsumerStatefulWidget {
  const _GaveItAwayButton({required this.onDone});

  final Future<void> Function()? onDone;

  @override
  ConsumerState<_GaveItAwayButton> createState() => _GaveItAwayButtonState();
}

class _GaveItAwayButtonState extends ConsumerState<_GaveItAwayButton> {
  bool _busy = false;

  Future<void> _press() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    var message = 'You gave it away. Thank you!';
    var ok = true;
    try {
      await widget.onDone?.call();
    } catch (_) {
      ok = false;
      message = "Couldn't save that. Try again.";
    }
    if (ok && mounted) successHaptic(ref);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    // The user may have left (Back) while onDone ran: then there is nothing
    // to leave, and popping would remove the screen underneath.
    if (!mounted) return;
    if (ok) _leaveToScan(context);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => PebbleButton(
    label: 'I gave it away',
    tier: Tier.give,
    icon: Icons.check_rounded,
    onPressed: _busy ? null : _press,
  );
}

/// Item header: tilted emoji tile, item name and an optional detail line.
class _ItemHeader extends ConsumerWidget {
  const _ItemHeader({required this.scan, required this.subtitle});

  final ScanResult scan;
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final emoji = _emojiFor(ref, scan.categoryId);
    return Row(
      children: [
        Medallion.tier(tier: Tier.give, emoji: emoji, size: 64),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                scan.itemName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w900,
                  fontSize: 20,
                  height: 1.2,
                  color: Tokens.ink,
                ),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    subtitle!,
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
        ),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28),
    child: Semantics(
      liveRegion: true,
      label: label,
      child: ExcludeSemantics(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: Tokens.give,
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
      ),
    ),
  );
}

// --- Food: nearest pantry ----------------------------------------------------

class _FoodBody extends ConsumerWidget {
  const _FoodBody({required this.scan});

  final ScanResult scan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref.watch(givePantryProvider);
    return ListView(
      padding: _listPad,
      children: [
        _ItemHeader(scan: scan, subtitle: _daysLeftText(scan.daysLeft)),
        const SizedBox(height: 20),
        ...place.when(
          loading: () => const [_Loading(label: 'Finding a pantry near you')],
          error: (_, _) => const [
            _NoPantry(),
            SizedBox(height: 12),
            _PantryTip(),
          ],
          data: (data) => [
            if (data.location.isFallback) ...[
              const PebbleNotice(
                emoji: '📍',
                text: 'Showing places near Northeastern. Location is off.',
              ),
              const SizedBox(height: 12),
            ],
            if (data.pantry == null)
              const _NoPantry()
            else
              _PantryCard(pantry: data.pantry!),
            const SizedBox(height: 12),
            const _PantryTip(),
          ],
        ),
      ],
    );
  }
}

class _PantryTip extends StatelessWidget {
  const _PantryTip();

  @override
  Widget build(BuildContext context) => const PebbleNotice.tip(
    key: ValueKey('pantry-note'),
    emoji: '💡',
    text: kPantryNote,
  );
}

class _PantryCard extends ConsumerWidget {
  const _PantryCard({required this.pantry});

  final DropOff pantry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(settingsProvider.select((s) => s.units));
    final address = pantry.address?.trim() ?? '';
    final distance = formatDistance(pantry.distanceMeters, units);
    final detail = address.isEmpty ? distance : '$distance · $address';
    return PebbleCard(
      color: Tokens.give,
      radius: Tokens.rHero,
      padding: const EdgeInsets.all(22),
      shadowColor: Tokens.give,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Nearest food pantry',
            style: TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w800,
              fontSize: 14,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            pantry.name,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w900,
              fontSize: 24,
              height: 1.15,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            style: const TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w700,
              fontSize: 15,
              height: 1.35,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 18),
          PebbleButton(
            label: 'Directions',
            style: PebbleButtonStyle.tonal,
            tier: Tier.give,
            icon: Icons.near_me_rounded,
            semanticLabel: 'Directions to ${pantry.name}',
            onPressed: () {
              tapHaptic(ref);
              _openLink(ref, context, directionsUri(pantry.lat, pantry.lng));
            },
          ),
        ],
      ),
    );
  }
}

class _NoPantry extends StatelessWidget {
  const _NoPantry();

  @override
  Widget build(BuildContext context) => const _InfoCard(
    emoji: '🧭',
    title: 'No pantry found nearby',
    body: "Check a local food bank's website for hours and what they take.",
  );
}

/// Friendly card for "nothing here": big emoji tile, headline, one line.
class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.emoji,
    required this.title,
    required this.body,
  });

  final String emoji;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return PebbleCard(
      radius: Tokens.rHero,
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 26),
      child: Column(
        children: [
          Medallion.tier(tier: Tier.give, emoji: emoji, size: 72),
          const SizedBox(height: 20),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w900,
              fontSize: 20,
              height: 1.2,
              color: Tokens.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w700,
              fontSize: 15,
              height: 1.4,
              color: Tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}

// --- Object: nearby listings -------------------------------------------------

class _ObjectGive extends ConsumerStatefulWidget {
  const _ObjectGive({required this.scan});

  final ScanResult scan;

  @override
  ConsumerState<_ObjectGive> createState() => _ObjectGiveState();
}

class _ObjectGiveState extends ConsumerState<_ObjectGive> {
  /// Listings claimed from this screen: hidden at once, without a refetch.
  final Set<String> _removed = {};
  final Set<String> _claiming = {};

  String get _categoryId => widget.scan.categoryId;

  Future<void> _claim(Listing listing) async {
    if (_claiming.contains(listing.id)) return;
    tapHaptic(ref);
    setState(() => _claiming.add(listing.id));
    final messenger = ScaffoldMessenger.of(context);
    var message = '';
    var removeNow = false;
    var refetch = false;
    try {
      final deviceId = await ref.read(deviceIdProvider.future);
      final result = await ref
          .read(listingRepoProvider)
          .claim(listingId: listing.id, deviceId: deviceId);
      switch (result) {
        case ClaimResult.claimed:
          removeNow = true;
        case ClaimResult.alreadyClaimed:
          message = 'You already claimed this';
          refetch = true;
        case ClaimResult.unavailable:
          message = 'Someone else got there first';
          refetch = true;
      }
    } on ListingsUnavailable catch (e) {
      message = e.message;
    } catch (_) {
      message = const ListingsUnavailable().message;
    }
    if (message.isNotEmpty) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
    if (!mounted) return;
    setState(() {
      _claiming.remove(listing.id);
      if (removeNow) _removed.add(listing.id);
    });
    if (refetch) ref.invalidate(giveNearbyProvider(_categoryId));
    if (removeNow) {
      successHaptic(ref);
      // Not awaited: the row is already gone and the list stays usable.
      _showClaimed(listing);
    }
  }

  void _showClaimed(Listing listing) {
    showPebbleSheet<void>(
      context,
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 14),
          Center(
            child: Medallion.tier(tier: Tier.give, emoji: '🎉', size: 80),
          ),
          const SizedBox(height: 22),
          const Text(
            'Claimed',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w900,
              fontSize: 26,
              color: Tokens.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '“${listing.title}” is yours and is off the board now.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w700,
              fontSize: 15,
              height: 1.4,
              color: Tokens.muted,
            ),
          ),
          const SizedBox(height: 22),
          PebbleButton(
            label: 'Done',
            tier: Tier.give,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  Future<void> _openForm() async {
    tapHaptic(ref);
    final router = GoRouter.maybeOf(context);
    final bool? listed = router != null
        ? await router.push<bool>('/give/list', extra: widget.scan)
        : await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => ListItemScreen(scan: widget.scan),
            ),
          );
    if (listed == true && mounted) {
      ref.invalidate(giveNearbyProvider(_categoryId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final nearby = ref.watch(giveNearbyProvider(_categoryId));
    final showDemo = ref.watch(
      settingsProvider.select((s) => s.showDemoListings),
    );
    return PebbleScaffold(
      title: 'Give',
      showBack: true,
      scroll: false,
      padding: EdgeInsets.zero,
      bottom: PebbleButton(
        label: 'List yours',
        tier: Tier.give,
        icon: Icons.add_rounded,
        onPressed: _openForm,
      ),
      body: nearby.when(
        skipLoadingOnReload: true,
        loading: () => ListView(
          padding: _listPad,
          children: [
            _ItemHeader(scan: widget.scan, subtitle: null),
            const SizedBox(height: 12),
            const _Loading(label: 'Finding listings near you'),
          ],
        ),
        // The repo already fails soft; this covers a location failure.
        error: (_, _) => _list(null, const []),
        data: (data) => _list(data.location, [
          for (final l in data.listings)
            if (!_removed.contains(l.id) && (showDemo || !l.isDemo)) l,
        ]),
      ),
    );
  }

  Widget _list(UserLocation? location, List<Listing> items) {
    final count = items.length;
    final summary = switch (count) {
      0 => 'No similar items listed nearby yet',
      1 => '1 similar item listed nearby',
      _ => '$count similar items listed nearby',
    };
    return ListView(
      padding: _listPad,
      children: [
        _ItemHeader(scan: widget.scan, subtitle: summary),
        const SizedBox(height: 20),
        if (location != null && location.isFallback) ...[
          const PebbleNotice(
            emoji: '📍',
            text: 'Showing listings near Northeastern. Location is off.',
          ),
          const SizedBox(height: 14),
        ],
        if (items.isEmpty)
          const _InfoCard(
            emoji: '🤝',
            title: 'Nothing listed yet',
            body: 'List yours and a neighbor can claim it.',
          )
        else ...[
          const PebbleSectionHeader(
            'Nearby',
            padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
          ),
          for (final l in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _ListingCard(
                listing: l,
                emoji: _emojiFor(ref, l.categoryId),
                busy: _claiming.contains(l.id),
                onClaim: () => _claim(l),
              ),
            ),
        ],
      ],
    );
  }
}

class _ListingCard extends ConsumerWidget {
  const _ListingCard({
    required this.listing,
    required this.emoji,
    required this.busy,
    required this.onClaim,
  });

  final Listing listing;
  final String emoji;
  final bool busy;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(settingsProvider.select((s) => s.units));
    final distance = listing.distanceMeters;
    final url = listing.photoUrl;
    return PebbleCard(
      key: ValueKey('listing-${listing.id}'),
      radius: Tokens.rCardLg,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Medallion.tier(
                tier: Tier.give,
                emoji: emoji,
                image: url == null
                    ? null
                    : ResizeImage(NetworkImage(url), width: 192),
                size: 60,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      listing.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: Tokens.fontFamily,
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                        height: 1.2,
                        color: Tokens.ink,
                      ),
                    ),
                    if (distance != null || listing.isDemo)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            if (distance != null)
                              Text(
                                formatDistance(distance, units),
                                style: const TextStyle(
                                  fontFamily: Tokens.fontFamily,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  color: Tokens.muted,
                                ),
                              ),
                            if (listing.isDemo)
                              const PebbleChip(
                                label: 'demo',
                                tint: Tokens.giveTint,
                                ink: Tokens.giveInk,
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          PebbleButton(
            label: 'Claim',
            tier: Tier.give,
            height: 48,
            loading: busy,
            semanticLabel: 'Claim ${listing.title}',
            onPressed: busy ? null : onClaim,
          ),
        ],
      ),
    );
  }
}
