import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:second_look/core/models.dart';
import 'package:second_look/data/listing_repo.dart';

import '../support/fakes.dart';

const _lat = 42.3398;
const _lng = -71.0892;

Listing _l(
  String id,
  String title, {
  double dLat = 0,
  String category = 'cables',
  bool demo = false,
}) => Listing(
  id: id,
  title: title,
  categoryId: category,
  lat: _lat + dLat,
  lng: _lng,
  isDemo: demo,
);

Uint8List _jpeg(int w, int h) =>
    Uint8List.fromList(img.encodeJpg(img.Image(width: w, height: h)));

void main() {
  group('nearby', () {
    test('returns only open listings within radius, nearest first', () async {
      final store = FakeListingStore(
        listings: [
          _l('far', 'Far one', dLat: 0.02), // ~2.2 km
          _l('near', 'Near one', dLat: 0.001), // ~110 m
          _l('mid', 'Mid one', dLat: 0.01), // ~1.1 km
          _l('out', 'Out of range', dLat: 0.1), // ~11 km
          _l('other', 'Other category', category: 'lamps'),
        ],
      );
      final repo = ListingRepo(store);

      final found = await repo.nearby(
        categoryId: 'cables',
        lat: _lat,
        lng: _lng,
      );

      expect(found.map((l) => l.id), ['near', 'mid', 'far']);
      expect(found.first.distanceMeters, closeTo(111, 5));
    });

    test('a claimed listing no longer appears in nearby', () async {
      final repo = ListingRepo(
        FakeListingStore(listings: [_l('a', 'A'), _l('b', 'B', dLat: 0.001)]),
      );
      expect(
        await repo.claim(listingId: 'a', deviceId: 'dev-1'),
        ClaimResult.claimed,
      );

      final found = await repo.nearby(
        categoryId: 'cables',
        lat: _lat,
        lng: _lng,
      );
      expect(found.map((l) => l.id), ['b']);
    });

    test('sorts by distance even if the store does not', () async {
      final repo = ListingRepo(_UnsortedStore());
      final found = await repo.nearby(
        categoryId: 'cables',
        lat: _lat,
        lng: _lng,
      );
      expect(found.map((l) => l.id), ['x', 'y', 'z']);
    });

    test('fails soft to an empty list when the store fails', () async {
      final store = FakeListingStore(listings: [_l('a', 'A')])
        ..failNearby = true;
      final found = await ListingRepo(
        store,
      ).nearby(categoryId: 'cables', lat: _lat, lng: _lng);
      expect(found, isEmpty);
    });
  });

  group('claim', () {
    test(
      'claiming the same listing twice from one device returns alreadyClaimed',
      () async {
        final repo = ListingRepo(FakeListingStore(listings: [_l('a', 'A')]));
        expect(
          await repo.claim(listingId: 'a', deviceId: 'dev-1'),
          ClaimResult.claimed,
        );
        expect(
          await repo.claim(listingId: 'a', deviceId: 'dev-1'),
          ClaimResult.alreadyClaimed,
        );
      },
    );

    test('another device gets unavailable once it is claimed', () async {
      final repo = ListingRepo(FakeListingStore(listings: [_l('a', 'A')]));
      await repo.claim(listingId: 'a', deviceId: 'dev-1');
      expect(
        await repo.claim(listingId: 'a', deviceId: 'dev-2'),
        ClaimResult.unavailable,
      );
    });

    test('a store failure surfaces as ListingsUnavailable', () async {
      final store = FakeListingStore(listings: [_l('a', 'A')])
        ..failClaim = true;
      expect(
        () => ListingRepo(store).claim(listingId: 'a', deviceId: 'dev-1'),
        throwsA(isA<ListingsUnavailable>()),
      );
    });

    test('parseClaimResult maps every RPC value', () {
      expect(parseClaimResult('claimed'), ClaimResult.claimed);
      expect(parseClaimResult('already_claimed'), ClaimResult.alreadyClaimed);
      expect(parseClaimResult('unavailable'), ClaimResult.unavailable);
      expect(parseClaimResult('not_found'), ClaimResult.unavailable);
      expect(parseClaimResult('surprise'), ClaimResult.unavailable);
      expect(parseClaimResult(null), ClaimResult.unavailable);
    });
  });

  group('create', () {
    test('inserts a listing with the device id and category', () async {
      final store = FakeListingStore();
      final outcome = await ListingRepo(store).create(
        deviceId: 'dev-1',
        title: '  USB-C cable ',
        categoryId: 'cables',
        lat: _lat,
        lng: _lng,
      );

      expect(outcome.id, 'new-1');
      expect(outcome.photoSkipped, isFalse);
      expect(store.inserts, hasLength(1));
      final row = store.inserts.single;
      expect(row.deviceId, 'dev-1');
      expect(row.categoryId, 'cables');
      expect(row.title, 'USB-C cable');
      expect(row.lat, _lat);
      expect(row.lng, _lng);
      expect(row.photoUrl, isNull);
      expect(store.uploads, isEmpty);
    });

    test('downscales the photo to 1024 px JPEG before upload', () async {
      final store = FakeListingStore();
      final outcome = await ListingRepo(store).create(
        deviceId: 'dev-1',
        title: 'Lamp',
        categoryId: 'lamps',
        lat: _lat,
        lng: _lng,
        photo: _jpeg(3000, 1500),
      );

      expect(outcome.photoSkipped, isFalse);
      final sent = img.decodeJpg(store.uploadedBytes.single)!;
      expect(sent.width, 1024);
      expect(sent.height, 512);
      expect(store.inserts.single.photoUrl, startsWith('https://photos.test/'));
    });

    test('does not upscale a small photo', () async {
      final out = downscaleJpeg(_jpeg(200, 100))!;
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, 200);
      expect(decoded.height, 100);
    });

    test('creates without a photo when the upload fails', () async {
      final store = FakeListingStore()..failUpload = true;
      final outcome = await ListingRepo(store).create(
        deviceId: 'dev-1',
        title: 'Lamp',
        categoryId: 'lamps',
        lat: _lat,
        lng: _lng,
        photo: _jpeg(100, 100),
      );

      expect(outcome.photoSkipped, isTrue);
      expect(store.inserts.single.photoUrl, isNull);
    });

    test('creates without a photo when the bytes are not an image', () async {
      final store = FakeListingStore();
      final outcome = await ListingRepo(store).create(
        deviceId: 'dev-1',
        title: 'Lamp',
        categoryId: 'lamps',
        lat: _lat,
        lng: _lng,
        photo: Uint8List.fromList([1, 2, 3]),
      );

      expect(outcome.photoSkipped, isTrue);
      expect(store.uploads, isEmpty);
      expect(store.inserts, hasLength(1));
    });

    test('a store failure surfaces as ListingsUnavailable', () async {
      final store = FakeListingStore()..failInsert = true;
      expect(
        () => ListingRepo(store).create(
          deviceId: 'dev-1',
          title: 'Lamp',
          categoryId: 'lamps',
          lat: _lat,
          lng: _lng,
        ),
        throwsA(
          isA<ListingsUnavailable>().having(
            (e) => e.message,
            'message',
            "Can't reach the swap board right now. Try again.",
          ),
        ),
      );
    });
  });

  group('SupabaseListingStore without a Supabase project', () {
    test('every call fails with ListingsUnavailable', () async {
      final store = SupabaseListingStore();
      await expectLater(
        store.nearby(categoryId: 'c', lat: 0, lng: 0, radiusMeters: 1),
        throwsA(isA<ListingsUnavailable>()),
      );
      await expectLater(
        store.claim('id', 'dev'),
        throwsA(isA<ListingsUnavailable>()),
      );
      await expectLater(
        store.uploadPhoto(Uint8List(1), 'dev'),
        throwsA(isA<ListingsUnavailable>()),
      );
    });
  });

  test('Listing.fromJson reads an nearby_listings row', () {
    final l = Listing.fromJson({
      'id': 'abc',
      'title': 'Desk lamp',
      'photo_url': null,
      'category_id': 'lamps',
      'lat': 42.34,
      'lng': -71.09,
      'is_demo': true,
      'distance_m': 480,
    });
    expect(l.id, 'abc');
    expect(l.isDemo, isTrue);
    expect(l.distanceMeters, 480.0);
    expect(l.photoUrl, isNull);
  });
}

class _UnsortedStore extends FakeListingStore {
  @override
  Future<List<Listing>> nearby({
    required String categoryId,
    required double lat,
    required double lng,
    required double radiusMeters,
  }) async => [
    Listing(
      id: 'z',
      title: 'z',
      categoryId: categoryId,
      lat: lat,
      lng: lng,
      isDemo: false,
      distanceMeters: 900,
    ),
    Listing(
      id: 'x',
      title: 'x',
      categoryId: categoryId,
      lat: lat,
      lng: lng,
      isDemo: false,
      distanceMeters: 100,
    ),
    Listing(
      id: 'y',
      title: 'y',
      categoryId: categoryId,
      lat: lat,
      lng: lng,
      isDemo: false,
      distanceMeters: 400,
    ),
  ];
}
