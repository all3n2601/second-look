import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../core/models.dart';
import 'image_prep.dart';

export 'image_prep.dart' show preparePhotoJpeg;

const String kListingPhotosBucket = 'listing-photos';
const double kDefaultNearbyRadiusMeters = 3000;

/// Listing coordinates are stored rounded to 3 decimals (about 100 m), so the
/// swap board never holds an exact home or dorm location.
double roundCoordinate(double degrees) => (degrees * 1000).round() / 1000;

/// Storage object name for a listing photo: a random uuid, nothing derived
/// from the device or the user (no folder, no device id).
String newListingPhotoPath() => '${const Uuid().v4()}.jpg';

/// Matches `length(title) <= 120` in the `listings_insert` policy (Postgres
/// counts characters, i.e. code points).
const int kMaxTitleLength = 120;

/// Backstop so a stalled connection cannot hold the UI busy forever.
const Duration kListingTimeout = Duration(seconds: 15);

/// The swap board could not be reached (no backend configured, offline, or a
/// server error). [message] is safe to show to the user.
class ListingsUnavailable implements Exception {
  const ListingsUnavailable();

  String get message => "Can't reach the swap board right now. Try again.";

  @override
  String toString() => 'ListingsUnavailable';
}

/// The listing itself is not valid (for example an empty title). [message] is
/// safe to show to the user.
class InvalidListing implements Exception {
  const InvalidListing(this.message);

  final String message;

  @override
  String toString() => 'InvalidListing: $message';
}

/// Trims [text] and cuts it to at most [max] code points (not UTF-16 units, so
/// an emoji is never split into a lone surrogate).
String clampTitle(String text, {int max = kMaxTitleLength}) {
  final trimmed = text.trim();
  final runes = trimmed.runes;
  if (runes.length <= max) return trimmed;
  return String.fromCharCodes(runes.take(max)).trimRight();
}

/// Result of [ListingRepo.create].
class CreateOutcome {
  const CreateOutcome({required this.id, required this.photoSkipped});

  final String id;

  /// A photo was given but could not be prepared or uploaded, so the listing
  /// was created without it.
  final bool photoSkipped;
}

/// Maps the `claim_listing` RPC's text result. `not_found` and anything
/// unexpected are treated as [ClaimResult.unavailable].
ClaimResult parseClaimResult(Object? value) => switch (value) {
  'claimed' => ClaimResult.claimed,
  'already_claimed' => ClaimResult.alreadyClaimed,
  _ => ClaimResult.unavailable,
};

/// Turns a picked photo into upload-ready bytes (null: not an image).
typedef PhotoPreparer = Future<Uint8List?> Function(Uint8List bytes);

/// Production preparer: [preparePhotoJpeg] on a background isolate. Tests
/// inject `(b) async => preparePhotoJpeg(b)` (isolates do not mix with
/// `testWidgets`' fake clock).
Future<Uint8List?> preparePhotoOffUiIsolate(Uint8List bytes) =>
    compute(preparePhotoJpeg, bytes);

/// Thin seam over the backend so screens and the repo can be tested without
/// Supabase. Implementations may throw anything; [ListingRepo] normalises.
abstract class ListingStore {
  /// Open listings of [categoryId] within [radiusMeters], nearest first, with
  /// [Listing.distanceMeters] set.
  Future<List<Listing>> nearby({
    required String categoryId,
    required double lat,
    required double lng,
    required double radiusMeters,
  });

  /// Inserts an open listing and returns its id.
  Future<String> insert({
    required String deviceId,
    required String title,
    required String categoryId,
    required double lat,
    required double lng,
    String? photoUrl,
  });

  Future<ClaimResult> claim(String listingId, String deviceId);

  /// Uploads JPEG [bytes] under a random name and returns the public URL.
  Future<String> uploadPhoto(Uint8List bytes);
}

/// What the screens use. Fails soft for reads and surfaces
/// [ListingsUnavailable] for writes.
class ListingRepo {
  const ListingRepo(
    this.store, {
    this.photoPreparer = preparePhotoOffUiIsolate,
    this.defaultRadiusMeters = kDefaultNearbyRadiusMeters,
    this.includeDemo = true,
  });

  final ListingStore store;
  final PhotoPreparer photoPreparer;

  /// Search radius used when [nearby] is not given one (Settings > "Search
  /// distance").
  final double defaultRadiusMeters;

  /// False hides seeded demo rows ([Listing.isDemo]) from [nearby].
  final bool includeDemo;

  /// Open listings of [categoryId] near the point, nearest first. Returns `[]`
  /// when the board cannot be reached, so the screen shows its empty state.
  Future<List<Listing>> nearby({
    required String categoryId,
    required double lat,
    required double lng,
    double? radiusMeters,
  }) async {
    try {
      final found = await store
          .nearby(
            categoryId: categoryId,
            lat: lat,
            lng: lng,
            radiusMeters: radiusMeters ?? defaultRadiusMeters,
          )
          .timeout(kListingTimeout);
      return [
        for (final l in found)
          if (includeDemo || !l.isDemo) l,
      ]..sort(
        (a, b) => (a.distanceMeters ?? double.infinity).compareTo(
          b.distanceMeters ?? double.infinity,
        ),
      );
    } catch (_) {
      return const [];
    }
  }

  /// Creates a listing. A [photo] that cannot be downscaled or uploaded never
  /// blocks the listing: it is created without one and
  /// [CreateOutcome.photoSkipped] is set. The title is trimmed and cut to
  /// [kMaxTitleLength] code points; an empty one throws [InvalidListing].
  /// Throws [ListingsUnavailable] when the listing itself cannot be saved.
  Future<CreateOutcome> create({
    required String deviceId,
    required String title,
    required String categoryId,
    required double lat,
    required double lng,
    Uint8List? photo,
  }) async {
    final cleanTitle = clampTitle(title);
    if (cleanTitle.isEmpty) {
      throw const InvalidListing('Add a title for your item.');
    }
    String? photoUrl;
    var photoSkipped = false;
    if (photo != null) {
      try {
        final jpeg = await photoPreparer(photo);
        if (jpeg == null) throw const FormatException('not an image');
        photoUrl = await store.uploadPhoto(jpeg).timeout(kListingTimeout);
      } catch (_) {
        photoUrl = null;
        photoSkipped = true;
      }
    }
    Future<String> insert(String? url) => store
        .insert(
          deviceId: deviceId,
          title: cleanTitle,
          categoryId: categoryId,
          lat: roundCoordinate(lat),
          lng: roundCoordinate(lng),
          photoUrl: url,
        )
        .timeout(kListingTimeout);
    try {
      return CreateOutcome(
        id: await insert(photoUrl),
        photoSkipped: photoSkipped,
      );
    } catch (_) {
      // The photo may be what the backend rejected (for example a storage URL
      // that fails the photo_url policy): list without it rather than lose
      // the listing.
      if (photoUrl == null) throw const ListingsUnavailable();
    }
    try {
      return CreateOutcome(id: await insert(null), photoSkipped: true);
    } catch (_) {
      throw const ListingsUnavailable();
    }
  }

  /// Claims a listing for this device. Throws [ListingsUnavailable] when the
  /// board cannot be reached.
  Future<ClaimResult> claim({
    required String listingId,
    required String deviceId,
  }) async {
    try {
      return await store.claim(listingId, deviceId).timeout(kListingTimeout);
    } catch (_) {
      throw const ListingsUnavailable();
    }
  }
}

/// [ListingStore] over Supabase (RPC `nearby_listings` and `claim_listing`,
/// table `listings`, storage bucket [kListingPhotosBucket]). Every call fails
/// with [ListingsUnavailable] when Supabase was not initialised (no config).
class SupabaseListingStore implements ListingStore {
  SupabaseListingStore();

  SupabaseClient get _client {
    try {
      final supabase = Supabase.instance;
      if (!supabase.isInitialized) throw const ListingsUnavailable();
      return supabase.client;
    } catch (_) {
      // Debug builds assert when uninitialised; release builds hit a late
      // field. Either way the config is missing.
      throw const ListingsUnavailable();
    }
  }

  @override
  Future<List<Listing>> nearby({
    required String categoryId,
    required double lat,
    required double lng,
    required double radiusMeters,
  }) async {
    final rows = await _client.rpc(
      'nearby_listings',
      params: {
        'p_category': categoryId,
        'p_lat': lat,
        'p_lng': lng,
        'p_radius_m': radiusMeters,
      },
    );
    return (rows as List)
        .cast<Map<String, dynamic>>()
        .map(Listing.fromJson)
        .toList();
  }

  @override
  Future<String> insert({
    required String deviceId,
    required String title,
    required String categoryId,
    required double lat,
    required double lng,
    String? photoUrl,
  }) async {
    final row = await _client
        .from('listings')
        .insert({
          'device_id': deviceId,
          'title': title,
          'category_id': categoryId,
          'lat': lat,
          'lng': lng,
          'photo_url': photoUrl,
        })
        .select('id')
        .single();
    return row['id'] as String;
  }

  @override
  Future<ClaimResult> claim(String listingId, String deviceId) async {
    final result = await _client.rpc(
      'claim_listing',
      params: {'listing_id': listingId, 'device_id': deviceId},
    );
    return parseClaimResult(result);
  }

  @override
  Future<String> uploadPhoto(Uint8List bytes) async {
    final bucket = _client.storage.from(kListingPhotosBucket);
    final path = newListingPhotoPath();
    await bucket.uploadBinary(
      path,
      bytes,
      fileOptions: const FileOptions(contentType: 'image/jpeg'),
    );
    return bucket.getPublicUrl(path);
  }
}
