import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:second_look/core/models.dart';
import 'package:second_look/data/listing_repo.dart';

import '../support/fakes.dart';
import '../support/jpeg_fixtures.dart';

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

/// Synchronous photo preparer: no isolates under the test clock.
ListingRepo _repo(ListingStore store) =>
    ListingRepo(store, photoPreparer: (b) async => preparePhotoJpeg(b));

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
      final repo = _repo(store);

      final found = await repo.nearby(
        categoryId: 'cables',
        lat: _lat,
        lng: _lng,
      );

      expect(found.map((l) => l.id), ['near', 'mid', 'far']);
      expect(found.first.distanceMeters, closeTo(111, 5));
    });

    test('a claimed listing no longer appears in nearby', () async {
      final repo = _repo(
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
      final repo = _repo(_UnsortedStore());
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
      final found = await _repo(store)
          .nearby(categoryId: 'cables', lat: _lat, lng: _lng);
      expect(found, isEmpty);
    });
  });

  group('claim', () {
    test(
      'claiming the same listing twice from one device returns alreadyClaimed',
      () async {
        final repo = _repo(FakeListingStore(listings: [_l('a', 'A')]));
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
      final repo = _repo(FakeListingStore(listings: [_l('a', 'A')]));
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
        () => _repo(store).claim(listingId: 'a', deviceId: 'dev-1'),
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
      final outcome = await _repo(store).create(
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
      // Rounded to 3 decimals (about 100 m) before it leaves the phone.
      expect(row.lat, 42.34);
      expect(row.lng, -71.089);
      expect(row.photoUrl, isNull);
      expect(store.uploads, isEmpty);
    });

    test('rounds the listed location to 3 decimals', () async {
      final store = FakeListingStore();
      await _repo(store).create(
        deviceId: 'dev-1',
        title: 'Lamp',
        categoryId: 'lamps',
        lat: 42.358123,
        lng: -71.089577,
      );
      expect(store.inserts.single.lat, 42.358);
      expect(store.inserts.single.lng, -71.09);
    });

    test('roundCoordinate keeps 3 decimals and is stable on rounded input', () {
      expect(roundCoordinate(42.3584999), 42.358);
      expect(roundCoordinate(42.3585001), 42.359);
      expect(roundCoordinate(-71.0), -71.0);
      expect(roundCoordinate(roundCoordinate(42.358123)), 42.358);
      expect(roundCoordinate(0.0004), 0.0);
    });

    test('photo storage path is a random uuid with no device id or folder', () {
      final a = newListingPhotoPath();
      final b = newListingPhotoPath();
      expect(a, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-'
          r'[0-9a-f]{4}-[0-9a-f]{12}\.jpg$')));
      expect(a, isNot(contains('/')));
      expect(a, isNot(b));
    });

    test('downscales the photo to 1024 px JPEG before upload', () async {
      final store = FakeListingStore();
      final outcome = await _repo(store).create(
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
      final out = preparePhotoJpeg(_jpeg(200, 100))!;
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, 200);
      expect(decoded.height, 100);
    });

    test('creates without a photo when the upload fails', () async {
      final store = FakeListingStore()..failUpload = true;
      final outcome = await _repo(store).create(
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

    test('retries the insert once without the photo when it was rejected', () async {
      final store = FakeListingStore()..failInsertWithPhoto = true;
      final outcome = await _repo(store).create(
        deviceId: 'dev-1',
        title: 'Lamp',
        categoryId: 'lamps',
        lat: _lat,
        lng: _lng,
        photo: _jpeg(100, 100),
      );

      expect(store.uploads, hasLength(1));
      expect(store.insertAttempts, 2);
      expect(outcome.photoSkipped, isTrue);
      expect(store.inserts, hasLength(1));
      expect(store.inserts.single.photoUrl, isNull);
    });

    test('no retry when there was no photo: one failed insert is final', () async {
      final store = FakeListingStore()..failInsert = true;
      await expectLater(
        _repo(store).create(
          deviceId: 'dev-1',
          title: 'Lamp',
          categoryId: 'lamps',
          lat: _lat,
          lng: _lng,
        ),
        throwsA(isA<ListingsUnavailable>()),
      );
      expect(store.insertAttempts, 1);
    });

    test('a failing retry still surfaces ListingsUnavailable', () async {
      final store = FakeListingStore()..failInsert = true;
      await expectLater(
        _repo(store).create(
          deviceId: 'dev-1',
          title: 'Lamp',
          categoryId: 'lamps',
          lat: _lat,
          lng: _lng,
          photo: _jpeg(100, 100),
        ),
        throwsA(isA<ListingsUnavailable>()),
      );
      expect(store.insertAttempts, 2);
    });

    test('creates without a photo when the bytes are not an image', () async {
      final store = FakeListingStore();
      final outcome = await _repo(store).create(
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
        () => _repo(store).create(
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

  group('photo privacy and orientation', () {
    test('strips EXIF including GPS, and resizes', () {
      final input = jpegWithGps(2000, 1000);

      // Precondition: the fixture really carries GPS (otherwise this test
      // proves nothing). It is also visible in the raw bytes.
      final before = img.decodeJpg(input)!;
      expect(before.exif.gpsIfd.containsKey(0x0002), isTrue);
      expect(before.exif.gpsIfd.containsKey(0x0004), isTrue);
      expect(hasExifSegment(input), isTrue);

      final out = preparePhotoJpeg(input)!;

      expect(hasExifSegment(out), isFalse);
      final after = img.decodeJpg(out)!;
      expect(after.width, 1024);
      expect(after.hasExif && !after.exif.isEmpty, isFalse);
      expect(after.exif.gpsIfd.isEmpty, isTrue);
      expect(after.exif.imageIfd.containsKey(0x010F), isFalse); // Make
    });

    test('strips EXIF from a photo that needs no resizing', () {
      final out = preparePhotoJpeg(jpegWithGps(200, 100))!;
      expect(hasExifSegment(out), isFalse);
      expect(img.decodeJpg(out)!.exif.gpsIfd.isEmpty, isTrue);
    });

    test('bakes orientation into the pixels before dropping it', () {
      // 80x40: left half red, right half blue, tagged "rotate 90 clockwise"
      // (orientation 6). Upright, red must be on top and blue at the bottom.
      final src = img.Image(width: 80, height: 40);
      for (final p in src) {
        p.setRgb(p.x < 40 ? 255 : 0, 0, p.x < 40 ? 0 : 255);
      }
      src.exif.imageIfd.orientation = 6;
      final input = Uint8List.fromList(img.encodeJpg(src, quality: 95));

      final out = preparePhotoJpeg(input)!;
      final result = img.decodeJpg(out)!;

      expect(result.width, 40);
      expect(result.height, 80);
      final top = result.getPixel(20, 10);
      final bottom = result.getPixel(20, 70);
      expect(top.r, greaterThan(200));
      expect(top.b, lessThan(60));
      expect(bottom.b, greaterThan(200));
      expect(bottom.r, lessThan(60));
      expect(result.exif.imageIfd.hasOrientation, isFalse);
      expect(hasExifSegment(out), isFalse);
    });

    test('the default preparer (background isolate) strips GPS too', () async {
      final store = FakeListingStore();
      await ListingRepo(store).create(
        deviceId: 'dev-1',
        title: 'Lamp',
        categoryId: 'lamps',
        lat: _lat,
        lng: _lng,
        photo: jpegWithGps(1500, 900),
      );

      final sent = store.uploadedBytes.single;
      expect(hasExifSegment(sent), isFalse);
      expect(img.decodeJpg(sent)!.width, 1024);
    });
  });

  group('title', () {
    test('is trimmed and cut to 120 code points', () async {
      final store = FakeListingStore();
      await _repo(store).create(
        deviceId: 'd',
        title: '  ${'a' * 130}  ',
        categoryId: 'c',
        lat: _lat,
        lng: _lng,
      );
      expect(store.inserts.single.title, 'a' * 120);
    });

    test('never splits an emoji at the boundary', () async {
      final store = FakeListingStore();
      // 119 letters, then an emoji (2 UTF-16 units, 1 code point), then more.
      await _repo(store).create(
        deviceId: 'd',
        title: '${'a' * 119}\u{1F600}bbb',
        categoryId: 'c',
        lat: _lat,
        lng: _lng,
      );
      final saved = store.inserts.single.title;
      expect(saved.runes.length, 120);
      expect(saved.endsWith('\u{1F600}'), isTrue);
      // Every UTF-16 unit is well formed (no lone surrogate).
      expect(() => Uri.encodeComponent(saved), returnsNormally);
    });

    test('an emoji straddling the limit is dropped whole, not halved', () {
      final clamped = clampTitle('${'a' * 120}\u{1F600}');
      expect(clamped, 'a' * 120);
    });

    test('an empty or blank title is rejected, not a network error', () async {
      final store = FakeListingStore();
      for (final t in ['', '   ', '\n\t']) {
        await expectLater(
          _repo(store).create(
            deviceId: 'd',
            title: t,
            categoryId: 'c',
            lat: _lat,
            lng: _lng,
          ),
          throwsA(
            isA<InvalidListing>().having(
              (e) => e.message,
              'message',
              'Add a title for your item.',
            ),
          ),
        );
      }
      expect(store.inserts, isEmpty);
      expect(store.uploads, isEmpty);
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
        store.uploadPhoto(Uint8List(1)),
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
