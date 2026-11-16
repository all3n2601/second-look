import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/disposal_rules.dart';
import '../../core/models.dart';
import '../../providers.dart';
import '../../theme/tokens.dart';
import '../shared/log_diversion.dart';

const String kTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const String kUserAgentPackage = 'edu.northeastern.secondlook';
const int kMaxDropOffs = 5;
const double kMapHeight = 150;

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

/// "0.4 mi", or whole feet under a tenth of a mile. Negative input is clamped
/// to zero ("0 ft"); NaN or infinity (no usable distance) gives "—".
String formatDistance(double meters) {
  if (!meters.isFinite) return '—';
  if (meters < 0) meters = 0;
  final miles = meters / _metersPerMile;
  if (miles < 0.1) return '${(meters * _feetPerMeter).round()} ft';
  return '${miles.toStringAsFixed(1)} mi';
}

/// Where the user is (or the fallback) and the nearest places for [ruleId].
class TossPlaces {
  const TossPlaces({required this.location, required this.dropOffs});

  final UserLocation location;
  final List<DropOff> dropOffs;
}

final tossPlacesProvider = FutureProvider.autoDispose.family<TossPlaces, String>(
  (ref, ruleId) async {
    final location = await ref.watch(locationProvider.future);
    final repo = await ref.watch(dropOffRepoProvider.future);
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
    );
  },
);

class TossScreen extends ConsumerWidget {
  const TossScreen({super.key, required this.ruleId, this.onDone});

  final String ruleId;

  /// Called by "Mark done". Defaults to logging a TOSS diversion for [ruleId];
  /// tests inject their own.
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
        return ScreenFrame(
          title: rule.name,
          // Trash-bound items (the guidance itself says household trash) are
          // not a diversion: nothing is logged and no toast says "done".
          footer: rule.divertsFromTrash
              ? MarkDoneButton(
                  onDone: onDone ?? logDiversionFor(ref, Tier.toss, rule.id),
                )
              : const MarkDoneButton(
                  onDone: null,
                  label: 'Got it',
                  showToast: false,
                ),
          child: _TossBody(rule: rule),
        );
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

/// After a successful "Mark done" (or "Got it"): go to the Scan tab root so
/// the item's other options cannot be logged a second time from Result. Without
/// a router (plain Navigator, as in tests) it pops the current route if it can.
void leaveToScan(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null) {
    Navigator.of(context).maybePop();
  } else {
    router.go('/scan');
  }
}

/// Scaffold with the shared back bar, optional sticky [footer].
class ScreenFrame extends StatelessWidget {
  const ScreenFrame({super.key, required this.title, required this.child, this.footer});

  final String title;
  final Widget child;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // As bottomNavigationBar so toasts appear above it, not over the button.
      bottomNavigationBar: footer == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
                child: footer,
              ),
            ),
      body: SafeArea(
        bottom: footer == null,
        child: Column(
          children: [
            SizedBox(
              height: 56,
              child: Row(
                children: [
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'Back',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                    onPressed: () => leaveToss(context),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 18),
                ],
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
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
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ),
    );
  }
}

class MarkDoneButton extends StatefulWidget {
  const MarkDoneButton({
    super.key,
    required this.onDone,
    this.label = 'Mark done',
    this.showToast = true,
  });

  final Future<void> Function()? onDone;

  /// Button text ("Got it" for items that are not a diversion).
  final String label;

  /// Whether a successful press shows the "Marked done" toast. Failures
  /// always show their error toast.
  final bool showToast;

  @override
  State<MarkDoneButton> createState() => _MarkDoneButtonState();
}

class _MarkDoneButtonState extends State<MarkDoneButton> {
  bool _busy = false;

  Future<void> _press() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    String message = 'Marked done';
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
    if (ok) leaveToScan(context);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: _busy ? null : _press,
        child: Text(widget.label),
      ),
    );
  }
}

class _TossBody extends ConsumerWidget {
  const _TossBody({required this.rule});

  final DisposalRule rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // No drop-off concept (empty osmFilter, e.g. items that go in the trash or
    // the blue bin): skip the places section, and the location request with it.
    final places = rule.osmFilter.isEmpty
        ? null
        : ref.watch(tossPlacesProvider(rule.id));
    final theme = Theme.of(context);
    final hazardous = rule.kind == ItemKind.hazardous;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
      children: [
        if (hazardous) ...[
          const Align(
            alignment: Alignment.centerLeft,
            child: _HazardChip(),
          ),
          const SizedBox(height: 8),
        ],
        Text(rule.hazard, style: theme.textTheme.bodySmall),
        const SizedBox(height: 10),
        Text(rule.guidance, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 12),
        if (places != null) ...places.when(
          loading: () => const [LoadingRow()],
          error: (_, _) => [_EmptyBlock(rule: rule)],
          data: (data) => [
            if (data.location.isFallback) ...[
              const InfoBanner(
                text: 'Showing places near Northeastern. Location is off.',
              ),
              const SizedBox(height: 10),
            ],
            if (data.dropOffs.isEmpty)
              _EmptyBlock(rule: rule)
            else ...[
              ExcludeSemantics(
                // Decorative: the list below carries the same information.
                child: _TossMap(
                  location: data.location,
                  dropOffs: data.dropOffs,
                ),
              ),
              const SizedBox(height: 10),
              if (rule.nearbyCaveat != null) ...[
                InfoBanner(
                  key: const ValueKey('toss-caveat'),
                  text: rule.nearbyCaveat!,
                ),
                const SizedBox(height: 6),
              ],
              for (final d in data.dropOffs) _DropOffRow(dropOff: d),
            ],
          ],
        ),
      ],
    );
  }
}

class _HazardChip extends StatelessWidget {
  const _HazardChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Tokens.toss,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        'Hazardous',
        style: Theme.of(
          context,
        ).textTheme.labelMedium?.copyWith(color: Tokens.ink),
      ),
    );
  }
}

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
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class InfoBanner extends StatelessWidget {
  const InfoBanner({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Tokens.paper2,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.place_outlined, size: 18, color: Tokens.ink),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: Tokens.ink, fontSize: 14)),
          ),
        ],
      ),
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
class _EmptyBlock extends StatelessWidget {
  const _EmptyBlock({required this.rule});

  final DisposalRule rule;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rule.nearbyCaveat != null) ...[
          InfoBanner(
            key: const ValueKey('toss-caveat'),
            text: rule.nearbyCaveat!,
          ),
          const SizedBox(height: 10),
        ],
        _EmptyCard(rule: rule),
      ],
    );
  }
}

class _EmptyCard extends ConsumerWidget {
  const _EmptyCard({required this.rule});

  final DisposalRule rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      decoration: BoxDecoration(
        color: Tokens.card,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        children: [
          const Icon(Icons.place_outlined, size: 56, color: Tokens.ink2),
          const SizedBox(height: 12),
          Text(
            'No drop-off found nearby',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            "Check your city's waste site for collection days and locations.",
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: Tokens.ink2),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            style: smallOutlinedButton,
            onPressed: () => openExternalLink(ref, context, Uri.tryParse(rule.source)),
            child: const Text('Open city waste site'),
          ),
        ],
      ),
    );
  }
}

final ButtonStyle smallOutlinedButton = OutlinedButton.styleFrom(
  foregroundColor: Tokens.ink,
  side: const BorderSide(color: Tokens.ink, width: 2),
  minimumSize: const Size(64, 48),
  tapTargetSize: MaterialTapTargetSize.padded,
  shape: const StadiumBorder(),
  padding: const EdgeInsets.symmetric(horizontal: 16),
  textStyle: const TextStyle(
    fontFamily: Tokens.bodyFont,
    fontSize: 14,
    fontWeight: FontWeight.w600,
  ),
);

class _DropOffRow extends ConsumerWidget {
  const _DropOffRow({required this.dropOff});

  final DropOff dropOff;

  String get _subtitle {
    final address = dropOff.address;
    if (address != null && address.trim().isNotEmpty) return address;
    final host = Uri.tryParse(dropOff.source)?.host ?? '';
    return host.isNotEmpty ? host : dropOff.source;
  }

  VoidCallback _open(WidgetRef ref, BuildContext context) => () =>
      openExternalLink(ref, context, directionsUri(dropOff.lat, dropOff.lng));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Tokens.paper2, width: 1.5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dropOff.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                Text(
                  _subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatDistance(dropOff.distanceMeters),
            style: const TextStyle(
              fontFamily: Tokens.displayFont,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              height: 1,
              color: Tokens.ink,
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            container: true,
            label: 'Directions to ${dropOff.name}',
            button: true,
            excludeSemantics: true,
            onTap: _open(ref, context),
            child: OutlinedButton(
              style: smallOutlinedButton,
              onPressed: _open(ref, context),
              child: const Text('Directions'),
            ),
          ),
        ],
      ),
    );
  }
}

class _TossMap extends ConsumerStatefulWidget {
  const _TossMap({required this.location, required this.dropOffs});

  final UserLocation location;
  final List<DropOff> dropOffs;

  @override
  ConsumerState<_TossMap> createState() => _TossMapState();
}

class _TossMapState extends ConsumerState<_TossMap> {
  late final TileProvider _tiles = ref.read(tileProviderFactoryProvider)();

  @override
  Widget build(BuildContext context) {
    final user = widget.location.point;
    final points = <LatLng>[
      user,
      for (final d in widget.dropOffs.take(kMaxDropOffs)) LatLng(d.lat, d.lng),
    ];
    final spread = points.any(
      (p) => p.latitude != user.latitude || p.longitude != user.longitude,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: kMapHeight,
        child: FlutterMap(
          options: MapOptions(
            initialCenter: user,
            initialZoom: 14,
            initialCameraFit: spread
                ? CameraFit.coordinates(
                    coordinates: points,
                    padding: const EdgeInsets.all(28),
                    maxZoom: 16,
                  )
                : null,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.none,
            ),
            backgroundColor: const Color(0xFFD6DDCE),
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
                  width: 28,
                  height: 28,
                  child: const _YouPin(key: ValueKey('toss-you')),
                ),
                for (final d in widget.dropOffs.take(kMaxDropOffs))
                  Marker(
                    point: LatLng(d.lat, d.lng),
                    width: 22,
                    height: 22,
                    child: const _DropPin(key: ValueKey('toss-pin')),
                  ),
              ],
            ),
            const SimpleAttributionWidget(
              source: Text(
                'OpenStreetMap contributors',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: Tokens.bodyFont,
                  fontSize: 11,
                  color: Tokens.ink,
                ),
              ),
              backgroundColor: Color(0xCCF5F7F1),
            ),
          ],
        ),
      ),
    );
  }
}

class _DropPin extends StatelessWidget {
  const _DropPin({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Tokens.toss,
        shape: BoxShape.circle,
        border: Border.all(color: Tokens.ink, width: 2.5),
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
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: Tokens.ink,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
        ),
      ),
    );
  }
}
