import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../data/listing_repo.dart';
import '../../data/photo_picker.dart';
import '../../providers.dart';
import '../../theme/tokens.dart';
import '../shared/log_diversion.dart';
import '../toss/toss_screen.dart';

/// "List an item": title prefilled from the scan, category fixed to the
/// scan's rule so listings stay matchable, optional photo, pickup near the
/// user's location. Pops with `true` once the listing is saved, and logs one
/// GIVE diversion for the scan's category at that point.
class ListItemScreen extends ConsumerStatefulWidget {
  const ListItemScreen({super.key, required this.scan});

  final ScanResult scan;

  @override
  ConsumerState<ListItemScreen> createState() => _ListItemScreenState();
}

class _ListItemScreenState extends ConsumerState<ListItemScreen> {
  late final TextEditingController _title = TextEditingController(
    text: clampTitle(widget.scan.itemName),
  );
  Uint8List? _photo;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _choosePhoto() async {
    final source = await showModalBottomSheet<PhotoSource>(
      context: context,
      backgroundColor: Tokens.card,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.of(context).pop(PhotoSource.camera),
            ),
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from library'),
              onTap: () => Navigator.of(context).pop(PhotoSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await ref.read(photoPickerProvider).pick(source: source);
      if (bytes != null && mounted) setState(() => _photo = bytes);
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              source == PhotoSource.camera
                  ? "Couldn't open the camera."
                  : "Couldn't open your photos.",
            ),
          ),
        );
    }
  }

  Future<void> _submit(UserLocation location) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    // Resolved up front: the screen may be left while the listing saves.
    final logGive = resolveDiversionLog(
      ref,
      Tier.give,
      widget.scan.categoryId,
    );
    var ok = false;
    var message = '';
    try {
      final deviceId = await ref.read(deviceIdProvider.future);
      final outcome = await ref
          .read(listingRepoProvider)
          .create(
            deviceId: deviceId,
            title: _title.text,
            categoryId: widget.scan.categoryId,
            lat: location.point.latitude,
            lng: location.point.longitude,
            photo: _photo,
          );
      ok = true;
      // The user's own scanned item was given away: count it once. Never
      // let a logging failure affect the saved listing or the flow.
      try {
        await logGive();
      } catch (_) {}
      message = outcome.photoSkipped ? 'Listed without the photo.' : 'Listed';
    } on InvalidListing catch (e) {
      message = e.message;
    } on ListingsUnavailable catch (e) {
      message = e.message;
    } catch (_) {
      message = const ListingsUnavailable().message;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    if (!mounted) return;
    if (ok) _leave(context);
    // After a successful leave this screen is usually gone; if it is not
    // (nothing to pop), do not leave the button stuck on its spinner.
    if (mounted) setState(() => _busy = false);
  }

  /// After a saved listing (which also logged the GIVE): go to the Scan tab
  /// root so the item's other options cannot be logged a second time from
  /// Result. Without a router (plain Navigator, as in tests) it pops with
  /// `true` so a Give screen underneath can refetch.
  void _leave(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router == null) {
      Navigator.of(context).maybePop(true);
    } else {
      router.go('/scan');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final location = ref.watch(locationProvider);
    final rule = ref
        .watch(ruleBookProvider)
        .value
        ?.byId(widget.scan.categoryId);
    final categoryName = rule?.name ?? widget.scan.categoryId;
    final here = location.value;
    final canSubmit = !_busy && here != null && _title.text.trim().isNotEmpty;

    return ScreenFrame(
      title: 'List an item',
      footer: SizedBox(
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Tokens.give,
            foregroundColor: Colors.white,
            disabledBackgroundColor: Tokens.give.withValues(alpha: 0.4),
            disabledForegroundColor: Colors.white,
          ),
          onPressed: canSubmit ? () => _submit(here) : null,
          child: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                )
              : const Text('List item'),
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
        children: [
          _PhotoSlot(
            photo: _photo,
            onTap: _busy ? null : _choosePhoto,
            onRemove: _busy ? null : () => setState(() => _photo = null),
          ),
          const SizedBox(height: 16),
          _Label('Title', theme),
          TextField(
            controller: _title,
            enabled: !_busy,
            maxLength: kMaxTitleLength,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            style: theme.textTheme.titleSmall,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              counterText: '',
              filled: true,
              fillColor: Tokens.card,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 14,
              ),
              border: _fieldBorder(Tokens.ink),
              enabledBorder: _fieldBorder(Tokens.ink),
              focusedBorder: _fieldBorder(Tokens.give),
              disabledBorder: _fieldBorder(Tokens.ink2),
            ),
          ),
          const SizedBox(height: 16),
          _Label('Category', theme),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Tokens.paper2,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(categoryName, style: theme.textTheme.labelLarge),
            ),
          ),
          const SizedBox(height: 16),
          _Label('Pickup near', theme),
          Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Tokens.card,
              border: Border.all(color: Tokens.ink, width: 2),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                const Icon(Icons.place_outlined, size: 20, color: Tokens.ink2),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    here == null
                        ? (location.hasError
                              ? 'Location unavailable'
                              : 'Finding your location')
                        : here.isFallback
                        ? 'Northeastern campus'
                        : 'Your current location',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
          if (here != null && here.isFallback) ...[
            const SizedBox(height: 6),
            Text(
              'Location is off, so this uses the Northeastern campus.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  static OutlineInputBorder _fieldBorder(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(6),
    borderSide: BorderSide(color: color, width: 2),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text, this.theme);

  final String text;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: theme.textTheme.labelLarge?.copyWith(color: Tokens.ink2),
    ),
  );
}

class _PhotoSlot extends StatelessWidget {
  const _PhotoSlot({
    required this.photo,
    required this.onTap,
    required this.onRemove,
  });

  final Uint8List? photo;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bytes = photo;
    if (bytes != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 160,
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                cacheWidth: 600,
                semanticLabel: 'Photo of your item',
                errorBuilder: (_, _, _) => const ColoredBox(
                  color: Tokens.paper2,
                  child: Center(
                    child: Icon(Icons.image_not_supported_outlined),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: onTap,
                child: const Text('Change photo'),
              ),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: onRemove,
                child: const Text('Remove'),
              ),
            ],
          ),
        ],
      );
    }
    return Material(
      color: Tokens.paper2,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Container(
          height: 112,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.photo_camera_outlined,
                size: 28,
                color: Tokens.ink,
              ),
              const SizedBox(height: 6),
              Text(
                'Add a photo (optional)',
                textAlign: TextAlign.center,
                style: theme.textTheme.labelLarge,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
