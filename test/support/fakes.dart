import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:mocktail/mocktail.dart';
import 'package:second_look/core/disposal_rules.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/data/dropoff_repo.dart';
import 'package:second_look/data/listing_repo.dart';
import 'package:second_look/data/photo_picker.dart';
import 'package:second_look/data/scan_api.dart';
import 'package:second_look/features/scan/camera_gateway.dart';

/// Camera double: [initResult] false simulates denied permission / no camera.
class FakeCameraGateway implements CameraGateway {
  FakeCameraGateway({
    this.initResult = true,
    this.captureThrows = false,
    this.onInit,
  });

  final bool initResult;

  /// Overrides [initResult] per call (1-based call number), e.g. to hold an
  /// init open with a Completer.
  final Future<bool> Function(int call)? onInit;

  /// Makes [capture] fail, as when the camera was taken away mid-scan.
  final bool captureThrows;
  int inits = 0;
  int captures = 0;
  int disposals = 0;

  @override
  Future<bool> init() async {
    inits++;
    final hook = onInit;
    return hook != null ? hook(inits) : initResult;
  }

  @override
  Widget preview() => const SizedBox.expand(key: ValueKey('fake-preview'));

  @override
  Future<Uint8List> capture() async {
    captures++;
    if (captureThrows) throw StateError('capture failed');
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  void dispose() => disposals++;
}

/// [ScanApi] whose outcome is completed by the test.
class FakeScanApi extends Fake implements ScanApi {
  final Completer<ScanOutcome> completer = Completer<ScanOutcome>();
  int calls = 0;

  @override
  Future<ScanOutcome> identify(Uint8List jpegBytes) {
    calls++;
    return completer.future;
  }
}

/// [ScanApi] double for the Use screen: [recipes] answers with [result] (or
/// throws [error]), optionally held open by [gate].
class FakeRecipesApi extends Fake implements ScanApi {
  FakeRecipesApi({this.result = const [], this.error, this.gate});

  List<Recipe> result;
  Object? error;
  Completer<void>? gate;
  final List<({String name, int? days})> calls = [];

  @override
  Future<List<Recipe>> recipes(String itemName, int? daysLeft) async {
    calls.add((name: itemName, days: daysLeft));
    await gate?.future;
    if (error != null) throw error!;
    return result;
  }
}

RuleBook loadRuleBook() =>
    RuleBook.fromJson(File('assets/disposal_rules.json').readAsStringSync());

const batteryScan = ScanResult(
  itemName: 'Lithium-ion battery',
  kind: ItemKind.hazardous,
  categoryId: 'battery_lithium',
  confidence: 0.92,
  condition: Condition.na,
  daysLeft: null,
  reusable: false,
);

const bananaScan = ScanResult(
  itemName: 'Bananas',
  kind: ItemKind.food,
  categoryId: 'food_scraps',
  confidence: 0.88,
  condition: Condition.good,
  daysLeft: 2,
  reusable: false,
);

/// Repo double: returns [result] (or throws [error]) and records the calls.
class FakeDropOffRepo extends Fake implements DropOffRepo {
  FakeDropOffRepo(this.result, {this.error, this.gate});

  final List<DropOff> result;
  final Object? error;

  /// When set, [nearest] waits for it (to hold the loading state open).
  final Completer<void>? gate;
  final List<({String key, double lat, double lng})> calls = [];

  @override
  Future<List<DropOff>> nearest(
    String key,
    double lat,
    double lng, {
    int limit = 5,
  }) async {
    calls.add((key: key, lat: lat, lng: lng));
    await gate?.future;
    if (error != null) throw error!;
    return result;
  }
}

/// Tile provider that serves a blank tile without touching the network.
class BlankTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(_blankPng);
}

final Uint8List _blankPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

/// In-memory swap board that behaves like the real backend: only open
/// listings are returned, within the radius, nearest first; a claim closes the
/// listing; a repeat claim by one device is `alreadyClaimed`.
class FakeListingStore implements ListingStore {
  FakeListingStore({List<Listing> listings = const []}) {
    for (final l in listings) {
      _listings.add(l);
      _open[l.id] = true;
    }
  }

  final List<Listing> _listings = [];
  final Map<String, bool> _open = {};
  final Map<String, Set<String>> _claims = {};

  bool failNearby = false;
  bool failInsert = false;

  /// Rejects any insert that carries a photo URL (as the RLS photo_url check
  /// would for an off-pattern URL); inserts without one succeed.
  bool failInsertWithPhoto = false;
  int insertAttempts = 0;
  bool failUpload = false;
  bool failClaim = false;

  /// Forces [claim]'s result (the listing is still closed, as if another
  /// device had claimed it).
  ClaimResult? claimOverride;

  /// Holds [claim] open until completed.
  Completer<void>? claimGate;

  int nearbyCalls = 0;
  final List<
    ({
      String deviceId,
      String title,
      String categoryId,
      double lat,
      double lng,
      String? photoUrl,
    })
  >
  inserts = [];
  final List<({int bytes})> uploads = [];
  final List<Uint8List> uploadedBytes = [];
  final List<({String id, String deviceId})> claimCalls = [];

  @override
  Future<List<Listing>> nearby({
    required String categoryId,
    required double lat,
    required double lng,
    required double radiusMeters,
  }) async {
    nearbyCalls++;
    if (failNearby) throw StateError('offline');
    final out = <Listing>[];
    for (final l in _listings) {
      if (_open[l.id] != true || l.categoryId != categoryId) continue;
      final d = haversineMeters(lat, lng, l.lat, l.lng);
      if (d > radiusMeters) continue;
      out.add(
        Listing(
          id: l.id,
          title: l.title,
          photoUrl: l.photoUrl,
          categoryId: l.categoryId,
          lat: l.lat,
          lng: l.lng,
          isDemo: l.isDemo,
          distanceMeters: d,
        ),
      );
    }
    out.sort((a, b) => a.distanceMeters!.compareTo(b.distanceMeters!));
    return out;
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
    insertAttempts++;
    if (failInsert) throw StateError('offline');
    if (failInsertWithPhoto && photoUrl != null) {
      throw StateError('rls: photo_url');
    }
    inserts.add((
      deviceId: deviceId,
      title: title,
      categoryId: categoryId,
      lat: lat,
      lng: lng,
      photoUrl: photoUrl,
    ));
    final id = 'new-${inserts.length}';
    _listings.add(
      Listing(
        id: id,
        title: title,
        photoUrl: photoUrl,
        categoryId: categoryId,
        lat: lat,
        lng: lng,
        isDemo: false,
      ),
    );
    _open[id] = true;
    return id;
  }

  @override
  Future<ClaimResult> claim(String listingId, String deviceId) async {
    claimCalls.add((id: listingId, deviceId: deviceId));
    await claimGate?.future;
    if (failClaim) throw StateError('offline');
    if (!_open.containsKey(listingId)) return ClaimResult.unavailable;
    final mine = _claims.putIfAbsent(listingId, () => {});
    if (mine.contains(deviceId)) return ClaimResult.alreadyClaimed;
    if (claimOverride != null) {
      _open[listingId] = false;
      return claimOverride!;
    }
    if (_open[listingId] != true) return ClaimResult.unavailable;
    mine.add(deviceId);
    _open[listingId] = false;
    return ClaimResult.claimed;
  }

  @override
  Future<String> uploadPhoto(Uint8List bytes) async {
    uploads.add((bytes: bytes.length));
    uploadedBytes.add(bytes);
    if (failUpload) throw StateError('storage down');
    return 'https://photos.test/${uploads.length}.jpg';
  }
}

/// Photo picker double: returns [result] (null simulates cancelling).
class FakePhotoPicker implements PhotoPicker {
  FakePhotoPicker(this.result, {this.throws = false});

  final Uint8List? result;
  final bool throws;
  final List<PhotoSource> requested = [];

  @override
  Future<Uint8List?> pick({PhotoSource source = PhotoSource.camera}) async {
    requested.add(source);
    if (throws) throw StateError('no camera');
    return result;
  }
}
