import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/haptics.dart';
import '../../core/models.dart';
import '../../data/listing_repo.dart';
import '../../data/photo_picker.dart';
import '../../providers.dart';
import '../../theme/tokens.dart';
import '../../widgets/widgets.dart';
import '../shared/log_diversion.dart';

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
    tapHaptic(ref);
    final source = await showPebbleSheet<PhotoSource>(
      context,
      title: 'Add a photo',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          PebbleNavTile(
            title: 'Take a photo',
            leading: const PebbleLeading(icon: Icons.photo_camera_rounded),
            onTap: () => Navigator.of(ctx).pop(PhotoSource.camera),
          ),
          const SizedBox(height: 10),
          PebbleNavTile(
            title: 'Choose from library',
            leading: const PebbleLeading(icon: Icons.photo_library_rounded),
            onTap: () => Navigator.of(ctx).pop(PhotoSource.gallery),
          ),
        ],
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
    final logGive = resolveDiversionLog(ref, Tier.give, widget.scan.categoryId);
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
    if (ok && mounted) successHaptic(ref);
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
    final location = ref.watch(locationProvider);
    final rule = ref
        .watch(ruleBookProvider)
        .value
        ?.byId(widget.scan.categoryId);
    final categoryName = rule?.name ?? widget.scan.categoryId;
    final emoji = (rule?.emoji.isNotEmpty ?? false) ? rule!.emoji : '📦';
    final here = location.value;
    final titleBlank = _title.text.trim().isEmpty;
    final canSubmit = !_busy && here != null && !titleBlank;
    final condition = switch (widget.scan.condition) {
      Condition.good => 'Good condition',
      Condition.fair => 'Fair condition',
      Condition.poor => 'Worn condition',
      Condition.na => null,
    };

    return PebbleScaffold(
      title: 'List an item',
      subtitle: 'A neighbor nearby can claim it.',
      showBack: true,
      bottom: PebbleButton(
        label: 'List item',
        tier: Tier.give,
        loading: _busy,
        onPressed: canSubmit ? () => _submit(here) : null,
      ),
      padding: const EdgeInsets.fromLTRB(
        Tokens.pagePad,
        18,
        Tokens.pagePad,
        24,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PhotoSlot(
            photo: _photo,
            emoji: emoji,
            onTap: _busy ? null : _choosePhoto,
            onRemove: _busy ? null : () => setState(() => _photo = null),
          ),
          const _Label('Title'),
          _TitleField(
            controller: _title,
            enabled: !_busy,
            onChanged: () => setState(() {}),
          ),
          if (titleBlank)
            const Padding(
              padding: EdgeInsets.fromLTRB(6, 8, 6, 0),
              child: Text(
                'Add a short title so neighbors know what it is.',
                style: TextStyle(
                  fontFamily: Tokens.fontFamily,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: Tokens.error,
                ),
              ),
            ),
          const _Label('Category'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PebbleChip(
                label: categoryName,
                emoji: emoji,
                tint: Tokens.giveTint,
                ink: Tokens.giveInk,
              ),
              if (condition != null) PebbleChip(label: condition),
            ],
          ),
          const _Label('Pickup near'),
          PebbleCard(
            radius: Tokens.rCard,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const PebbleLeading(emoji: '📍'),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    here == null
                        ? (location.hasError
                              ? 'Location unavailable'
                              : 'Finding your location')
                        : here.isFallback
                        ? 'Northeastern campus'
                        : 'Your current location',
                    style: const TextStyle(
                      fontFamily: Tokens.fontFamily,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: Tokens.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (here != null && here.isFallback) ...[
            const SizedBox(height: 10),
            const PebbleNotice(
              emoji: '📍',
              text: 'Location is off, so this uses the Northeastern campus.',
            ),
          ],
          const SizedBox(height: 10),
          const PebbleNotice.tip(
            emoji: '🔒',
            text:
                'Neighbors only see an approximate area, about 100 m wide, '
                'never your exact spot.',
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 22, 6, 8),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: Tokens.fontFamily,
          fontWeight: FontWeight.w800,
          fontSize: 15,
          color: Tokens.muted,
        ),
      ),
    ),
  );
}

class _TitleField extends StatelessWidget {
  const _TitleField({
    required this.controller,
    required this.enabled,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(Tokens.rCard),
      borderSide: BorderSide(color: c, width: w),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Tokens.rCard),
        boxShadow: Tokens.cardShadow,
      ),
      child: TextField(
        controller: controller,
        enabled: enabled,
        maxLength: kMaxTitleLength,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        cursorColor: Tokens.give,
        style: const TextStyle(
          fontFamily: Tokens.fontFamily,
          fontWeight: FontWeight.w800,
          fontSize: 17,
          color: Tokens.ink,
        ),
        onChanged: (_) => onChanged(),
        decoration: InputDecoration(
          counterText: '',
          hintText: 'What are you giving away?',
          hintStyle: const TextStyle(
            fontFamily: Tokens.fontFamily,
            fontWeight: FontWeight.w700,
            color: Tokens.faint,
          ),
          filled: true,
          fillColor: Tokens.surface,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 16,
          ),
          border: border(Colors.transparent, 0),
          enabledBorder: border(Colors.transparent, 0),
          disabledBorder: border(Colors.transparent, 0),
          focusedBorder: border(Tokens.give, 2),
        ),
      ),
    );
  }
}

class _PhotoSlot extends StatelessWidget {
  const _PhotoSlot({
    required this.photo,
    required this.emoji,
    required this.onTap,
    required this.onRemove,
  });

  final Uint8List? photo;
  final String emoji;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final bytes = photo;
    if (bytes != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 190,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Tokens.rHero),
              boxShadow: Tokens.cardShadow,
            ),
            child: Image.memory(
              bytes,
              fit: BoxFit.cover,
              cacheWidth: 600,
              semanticLabel: 'Photo of your item',
              errorBuilder: (_, _, _) => const ColoredBox(
                color: Tokens.track,
                child: Center(child: Icon(Icons.image_not_supported_outlined)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: PebbleButton(
                  label: 'Change photo',
                  style: PebbleButtonStyle.tonal,
                  tier: Tier.give,
                  height: Tokens.minTap,
                  onPressed: onTap,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PebbleButton(
                  label: 'Remove',
                  style: PebbleButtonStyle.outline,
                  tier: Tier.give,
                  height: Tokens.minTap,
                  onPressed: onRemove,
                ),
              ),
            ],
          ),
        ],
      );
    }
    return PebbleCard(
      radius: Tokens.rHero,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      onTap: onTap,
      semanticLabel: 'Add a photo (optional)',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Medallion.tier(tier: Tier.give, emoji: emoji, size: 64),
          const SizedBox(height: 14),
          const Text(
            'Add a photo (optional)',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w900,
              fontSize: 17,
              color: Tokens.ink,
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            'A clear photo gets claimed faster.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: Tokens.fontFamily,
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: Tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}
