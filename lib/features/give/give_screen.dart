import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../data/dropoff_repo.dart';
import '../../data/listing_repo.dart';
import '../../providers.dart';
import '../../theme/tokens.dart';
import '../shared/kind_icon.dart';
import '../shared/log_diversion.dart';
import '../toss/toss_screen.dart';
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

final ButtonStyle _giveButton = FilledButton.styleFrom(
  backgroundColor: Tokens.give,
  foregroundColor: Colors.white,
  minimumSize: const Size(64, 48),
  tapTargetSize: MaterialTapTargetSize.padded,
);

class GiveScreen extends ConsumerWidget {
  const GiveScreen({super.key, required this.scan, this.onDone});

  final ScanResult scan;

  /// Called by "Mark done" on the food view. Defaults to logging a GIVE
  /// diversion for [scan]'s category; tests inject their own.
  final Future<void> Function()? onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final food = scan.kind == ItemKind.food;
    return food
        ? ScreenFrame(
            title: 'Give',
            footer: MarkDoneButton(
              onDone: onDone ?? logDiversionFor(ref, Tier.give, scan.categoryId),
            ),
            child: _FoodBody(scan: scan),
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

class _ItemTag extends StatelessWidget {
  const _ItemTag({required this.scan, required this.subtitle});

  final ScanResult scan;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: Tokens.paper2,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Icon(kindIcon(scan.kind), size: 30, color: Tokens.ink),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                scan.itemName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
              if (subtitle != null)
                Text(subtitle!, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

// --- Food: nearest pantry ----------------------------------------------------

class _FoodBody extends ConsumerWidget {
  const _FoodBody({required this.scan});

  final ScanResult scan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref.watch(givePantryProvider);
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
      children: [
        _ItemTag(scan: scan, subtitle: _daysLeftText(scan.daysLeft)),
        const SizedBox(height: 14),
        ...place.when(
          loading: () => const [LoadingRow(label: 'Finding a pantry near you')],
          error: (_, _) => const [_NoPantry()],
          data: (data) => [
            if (data.location.isFallback) ...[
              const InfoBanner(
                text: 'Showing places near Northeastern. Location is off.',
              ),
              const SizedBox(height: 10),
            ],
            if (data.pantry == null)
              const _NoPantry()
            else
              _PantryCard(pantry: data.pantry!),
            const SizedBox(height: 12),
            const InfoBanner(
              key: ValueKey('pantry-note'),
              text: kPantryNote,
            ),
          ],
        ),
      ],
    );
  }
}

class _PantryCard extends ConsumerWidget {
  const _PantryCard({required this.pantry});

  final DropOff pantry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final address = pantry.address?.trim() ?? '';
    final detail = address.isEmpty
        ? formatDistance(pantry.distanceMeters)
        : '${formatDistance(pantry.distanceMeters)} · $address';
    void open() => openExternalLink(
      ref,
      context,
      directionsUri(pantry.lat, pantry.lng),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
      decoration: BoxDecoration(
        color: Tokens.give,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            pantry.name,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: Colors.white,
              fontSize: 20,
            ),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              detail,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: Colors.white),
            ),
          ),
          const SizedBox(height: 4),
          Semantics(
            container: true,
            button: true,
            label: 'Directions to ${pantry.name}',
            excludeSemantics: true,
            onTap: open,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                minimumSize: const Size(64, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
                padding: const EdgeInsets.only(right: 12),
                textStyle: const TextStyle(
                  fontFamily: Tokens.bodyFont,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: open,
              icon: const Icon(Icons.place_outlined, size: 18),
              label: const Text('Directions'),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoPantry extends StatelessWidget {
  const _NoPantry();

  @override
  Widget build(BuildContext context) {
    return _InfoCard(
      icon: Icons.place_outlined,
      title: 'No pantry found nearby',
      body: "Check a local food bank's website for hours and what they take.",
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      decoration: BoxDecoration(
        color: Tokens.card,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        children: [
          Icon(icon, size: 48, color: Tokens.ink2),
          const SizedBox(height: 10),
          Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            body,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: Tokens.ink2),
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
          message = 'Claimed';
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
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    if (!mounted) return;
    setState(() {
      _claiming.remove(listing.id);
      if (removeNow) _removed.add(listing.id);
    });
    if (refetch) ref.invalidate(giveNearbyProvider(_categoryId));
  }

  Future<void> _openForm() async {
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
    final theme = Theme.of(context);
    return ScreenFrame(
      title: 'Give',
      footer: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          style: _giveButton,
          onPressed: _openForm,
          icon: const Icon(Icons.add, size: 20),
          label: const Text('List yours'),
        ),
      ),
      child: nearby.when(
        skipLoadingOnReload: true,
        loading: () => ListView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          children: [
            _ItemTag(scan: widget.scan, subtitle: null),
            const LoadingRow(label: 'Finding listings near you'),
          ],
        ),
        // The repo already fails soft; this covers a location failure.
        error: (_, _) => _list(theme, null, const []),
        data: (data) => _list(
          theme,
          data.location,
          [
            for (final l in data.listings)
              if (!_removed.contains(l.id)) l,
          ],
        ),
      ),
    );
  }

  Widget _list(ThemeData theme, UserLocation? location, List<Listing> items) {
    final count = items.length;
    final summary = switch (count) {
      0 => 'No similar items listed nearby yet',
      1 => '1 similar item listed nearby',
      _ => '$count similar items listed nearby',
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
      children: [
        _ItemTag(scan: widget.scan, subtitle: summary),
        const SizedBox(height: 12),
        if (location != null && location.isFallback) ...[
          const InfoBanner(
            text: 'Showing listings near Northeastern. Location is off.',
          ),
          const SizedBox(height: 10),
        ],
        if (items.isEmpty)
          const _InfoCard(
            icon: Icons.inventory_2_outlined,
            title: 'Nothing listed yet',
            body: 'List yours and a neighbor can claim it.',
          )
        else ...[
          Text(
            'Nearby',
            style: theme.textTheme.labelLarge?.copyWith(color: Tokens.ink2),
          ),
          const SizedBox(height: 6),
          for (final l in items)
            _ListingRow(
              listing: l,
              busy: _claiming.contains(l.id),
              onClaim: () => _claim(l),
            ),
        ],
      ],
    );
  }
}

class _ListingRow extends StatelessWidget {
  const _ListingRow({
    required this.listing,
    required this.busy,
    required this.onClaim,
  });

  final Listing listing;
  final bool busy;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final distance = listing.distanceMeters;
    return Container(
      key: ValueKey('listing-${listing.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      constraints: const BoxConstraints(minHeight: 68),
      decoration: BoxDecoration(
        color: Tokens.card,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          _Thumb(url: listing.photoUrl),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  listing.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  children: [
                    if (distance != null)
                      Text(
                        formatDistance(distance),
                        style: theme.textTheme.bodySmall,
                      ),
                    if (listing.isDemo) const _DemoTag(),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            container: true,
            button: true,
            enabled: !busy,
            label: 'Claim ${listing.title}',
            excludeSemantics: true,
            onTap: busy ? null : onClaim,
            child: FilledButton(
              style: _giveButton,
              onPressed: busy ? null : onClaim,
              child: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Claim'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    const fallback = Icon(Icons.inventory_2_outlined, color: Tokens.ink);
    return Container(
      width: 48,
      height: 48,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Tokens.paper2,
        borderRadius: BorderRadius.circular(4),
      ),
      child: url == null
          ? fallback
          : Image.network(
              url!,
              fit: BoxFit.cover,
              cacheWidth: 144,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

class _DemoTag extends StatelessWidget {
  const _DemoTag();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Tokens.ink2, width: 1.5),
      ),
      child: Text(
        'demo',
        style: Theme.of(
          context,
        ).textTheme.labelSmall?.copyWith(color: Tokens.ink2),
      ),
    );
  }
}
