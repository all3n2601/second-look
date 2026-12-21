import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:image/image.dart' as img;
import 'package:second_look/core/models.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/data/dropoff_repo.dart';
import 'package:second_look/data/listing_repo.dart';
import 'package:second_look/data/scan_api.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:second_look/data/settings_repo.dart';
import 'package:second_look/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fakes.dart';

const _lat = 42.3398;
const _lng = -71.0892;

ScanResult _scan(String id, ItemKind kind) => ScanResult(
  itemName: id,
  kind: kind,
  categoryId: id,
  confidence: 0.9,
  condition: Condition.good,
  daysLeft: null,
  reusable: false,
);

Listing _listing(
  String id, {
  double dLat = 0,
  bool demo = false,
  String category = 'cables',
}) => Listing(
  id: id,
  title: 'Item $id',
  categoryId: category,
  lat: _lat + dLat,
  lng: _lng,
  isDemo: demo,
);

Uint8List _jpeg() =>
    Uint8List.fromList(img.encodeJpg(img.Image(width: 32, height: 24)));

Map<String, dynamic> _goodBody() => {
  'item_name': 'AA battery',
  'kind': 'hazardous',
  'category_id': 'battery_alkaline',
  'confidence': 0.9,
  'condition': 'n/a',
  'days_left': null,
  'reusable': false,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final rules = loadRuleBook();

  group('ListingRepo radius and demo filter', () {
    final store = FakeListingStore(
      listings: [
        _listing('near', dLat: 0.001),
        _listing('mid', dLat: 0.045), // ~5 km
        _listing('far', dLat: 0.15), // ~16.7 km
        _listing('demo', dLat: 0.002, demo: true),
      ],
    );

    test('default radius stays 3 km and demo rows are included', () async {
      final found = await ListingRepo(store)
          .nearby(categoryId: 'cables', lat: _lat, lng: _lng);
      expect(found.map((l) => l.id), ['near', 'demo']);
    });

    test('defaultRadiusMeters widens the search', () async {
      final repo = ListingRepo(store, defaultRadiusMeters: 10000);
      final found = await repo.nearby(
        categoryId: 'cables',
        lat: _lat,
        lng: _lng,
      );
      expect(found.map((l) => l.id), ['near', 'demo', 'mid']);
    });

    test('an explicit radius overrides the default', () async {
      final repo = ListingRepo(store, defaultRadiusMeters: 10000);
      final found = await repo.nearby(
        categoryId: 'cables',
        lat: _lat,
        lng: _lng,
        radiusMeters: 500,
      );
      expect(found.map((l) => l.id), ['near', 'demo']);
    });

    test('includeDemo false drops demo rows only', () async {
      final repo = ListingRepo(
        store,
        defaultRadiusMeters: 10000,
        includeDemo: false,
      );
      final found = await repo.nearby(
        categoryId: 'cables',
        lat: _lat,
        lng: _lng,
      );
      expect(found.map((l) => l.id), ['near', 'mid']);
    });
  });

  group('DropOffRepo radius', () {
    late List<String> queries;
    late http.Client client;

    setUp(() {
      queries = [];
      client = http_testing.MockClient((req) async {
        queries.add(req.bodyFields['data']!);
        return http.Response('{"elements": []}', 200);
      });
    });

    Future<String> loadAsset(String _) async => '[]';

    test('defaults to 5 km', () async {
      await DropOffRepo(
        client: client,
        rules: rules,
        loadAsset: loadAsset,
      ).nearest('battery_lithium', _lat, _lng);
      expect(queries.single, contains('around:5000,'));
    });

    test('radiusMeters goes into the Overpass query', () async {
      await DropOffRepo(
        client: client,
        rules: rules,
        loadAsset: loadAsset,
        radiusMeters: 25000,
      ).nearest('battery_lithium', _lat, _lng);
      expect(queries.single, contains('around:25000,'));
      await DropOffRepo(
        client: client,
        rules: rules,
        loadAsset: loadAsset,
        radiusMeters: 2000,
      ).nearest(kPantryKey, _lat, _lng);
      expect(queries.last, contains('around:2000,'));
    });

    test('keeps the seed fallback when Overpass finds nothing', () async {
      final repo = DropOffRepo(
        client: client,
        rules: rules,
        loadAsset: (_) async =>
            '[{"name":"Seeded","lat":42.34,"lng":-71.089,"address":null,'
            '"categories":["battery_lithium"],"source":"s"}]',
        radiusMeters: 2000,
      );
      final out = await repo.nearest('battery_lithium', _lat, _lng);
      expect(out.single.name, 'Seeded');
    });
  });

  group('ScanApi honours identifyWithAi', () {
    late int posts;
    late InMemoryScanCache cache;
    late bool enabled;

    setUp(() {
      posts = 0;
      enabled = true;
      cache = InMemoryScanCache();
    });

    ScanApi api() => ScanApi(
      client: http_testing.MockClient((req) async {
        posts++;
        return http.Response(jsonEncode(_goodBody()), 200);
      }),
      endpoint: Uri.parse('https://example.test/functions/v1/identify'),
      anonKey: 'k',
      rules: rules,
      cache: cache,
      downscaler: (b) async => b,
      identifyEnabled: () => enabled,
    );

    test('on: uploads as before', () async {
      final out = await api().identify(_jpeg());
      expect(out.result?.categoryId, 'battery_alkaline');
      expect(posts, 1);
    });

    test(
      'off: identify makes no network call and asks for a manual pick',
      () async {
        enabled = false;
        final out = await api().identify(_jpeg());
        expect(out.result, isNull);
        expect(out.failure, ScanFailure.unrecognized);
        expect(posts, 0);
        expect(await cache.recent(), isEmpty);
      },
    );

    test('off: even a cached photo is not looked up or returned', () async {
      final a = api();
      await a.identify(_jpeg()); // fills the cache while on
      expect(posts, 1);
      enabled = false;
      final out = await a.identify(_jpeg());
      expect(out.failure, ScanFailure.unrecognized);
      expect(posts, 1);
    });

    test('off: recipes send nothing', () async {
      enabled = false;
      expect(await api().recipes('Bananas', 2), isEmpty);
      expect(posts, 0);
    });

    test('the setting is read per call, so flipping it takes effect', () async {
      final a = api();
      enabled = false;
      expect((await a.identify(_jpeg())).failure, ScanFailure.unrecognized);
      enabled = true;
      expect((await a.identify(_jpeg())).result, isNotNull);
      expect(posts, 1);
    });
  });

  group('ScanCache.clear', () {
    test('InMemoryScanCache removes everything', () async {
      final c = InMemoryScanCache();
      await c.put('a', _scan('x', ItemKind.hazardous));
      await c.put('b', _scan('y', ItemKind.food));
      await c.clear();
      expect(await c.recent(), isEmpty);
      expect(await c.get('a'), isNull);
      expect(await c.hazardousScanCount(), 0);
      await c.put('c', _scan('z', ItemKind.object)); // still usable
      expect((await c.recent()).single.categoryId, 'z');
    });

    test('SqfliteScanCache removes everything and stays usable', () async {
      final c = SqfliteScanCache(
        databaseFactory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(c.close);
      await c.put('a', _scan('x', ItemKind.hazardous));
      await c.put('b', _scan('y', ItemKind.food));
      await c.clear();
      expect(await c.recent(), isEmpty);
      expect(await c.get('a'), isNull);
      expect(await c.hazardousScanCount(), 0);
      await c.put('c', _scan('z', ItemKind.object));
      expect((await c.recent()).single.categoryId, 'z');
    });

    test('clear on an empty cache is a no-op', () async {
      await InMemoryScanCache().clear();
    });
  });

  group('SettingsGatedScanCache', () {
    late InMemoryScanCache inner;
    late bool enabled;
    late int cleared;
    late SettingsGatedScanCache gated;

    setUp(() {
      inner = InMemoryScanCache();
      enabled = true;
      cleared = 0;
      gated = SettingsGatedScanCache(
        inner,
        () => enabled,
        onCleared: () => cleared++,
      );
    });

    test('on: passes everything through', () async {
      await gated.put('a', _scan('x', ItemKind.hazardous));
      expect((await gated.get('a'))?.categoryId, 'x');
      expect((await gated.recent()).length, 1);
      expect(await gated.hazardousScanCount(), 1);
      expect(await inner.get('a'), isNotNull);
    });

    test('off: put is dropped', () async {
      enabled = false;
      await gated.put('a', _scan('x', ItemKind.hazardous));
      expect(await inner.recent(), isEmpty);
    });

    test('off: get, recent and the hazardous count see nothing', () async {
      await inner.put('a', _scan('x', ItemKind.hazardous));
      enabled = false;
      expect(await gated.get('a'), isNull);
      expect(await gated.recent(), isEmpty);
      expect(await gated.hazardousScanCount(), 0);
      enabled = true; // nothing was lost
      expect(await gated.get('a'), isNotNull);
    });

    test(
      'clear reaches the store even while off, then calls onCleared',
      () async {
        await inner.put('a', _scan('x', ItemKind.hazardous));
        enabled = false;
        await gated.clear();
        expect(await inner.recent(), isEmpty);
        expect(cleared, 1);
      },
    );
  });

  group('DiversionRepo.clearAll', () {
    final battery = rules.byId('battery_lithium')!;
    final textile = rules.byId('textile')!;

    test('InMemoryDiversionRepo empties the log', () async {
      final repo = InMemoryDiversionRepo();
      await repo.log(tier: Tier.toss, rule: battery);
      await repo.clearAll();
      final s = await repo.summary();
      expect(s.total, 0);
      expect(s.history, isEmpty);
      expect(s.kg, 0);
    });

    test(
      'SqfliteDiversionRepo deletes rows, keeps scan cache, stays usable',
      () async {
        final cache = InMemoryScanCache();
        await cache.put('a', _scan('x', ItemKind.hazardous));
        final repo = SqfliteDiversionRepo(
          databaseFactory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
          deviceId: () async => 'dev',
          scanCache: cache,
          mirror: ({
            required deviceId,
            required tier,
            required categoryId,
            required kg,
            required co2eKg,
          }) async {},
        );
        addTearDown(repo.close);
        await repo.log(tier: Tier.toss, rule: battery);
        await repo.log(tier: Tier.give, rule: textile);
        expect((await repo.summary()).total, 2);

        await repo.clearAll();
        final s = await repo.summary();
        expect(s.total, 0);
        expect(s.kg, 0);
        expect(s.co2eKg, 0);
        expect(s.hazardousSentToDropOff, 0);
        expect(s.history, isEmpty);
        expect(s.hazardousScanned, 1); // the scan cache is separate

        await repo.log(tier: Tier.use, rule: textile);
        expect((await repo.summary()).total, 1);
      },
    );
  });

  group('providers follow settings', () {
    ProviderContainer make({
      AppSettings settings = const AppSettings(),
      FakeListingStore? store,
      http.Client? client,
      ScanCache? rawCache,
    }) {
      final c = ProviderContainer(
        overrides: [
          initialSettingsProvider.overrideWithValue(settings),
          settingsRepoProvider.overrideWithValue(_NullSettingsRepo()),
          ruleBookProvider.overrideWith((ref) => rules),
          if (store != null) listingStoreProvider.overrideWithValue(store),
          if (client != null) httpClientProvider.overrideWithValue(client),
          if (rawCache != null)
            rawScanCacheProvider.overrideWithValue(rawCache),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('listing repo: radius and demo switch rebuild it', () async {
      final store = FakeListingStore(
        listings: [
          _listing('mid', dLat: 0.045), // ~5 km
          _listing('demo', dLat: 0.002, demo: true),
        ],
      );
      final c = make(
        settings: const AppSettings(searchRadiusKm: 2),
        store: store,
      );
      Future<List<String>> ids() async => [
        for (final l
            in await c
                .read(listingRepoProvider)
                .nearby(categoryId: 'cables', lat: _lat, lng: _lng))
          l.id,
      ];

      expect(await ids(), ['demo']);
      c.read(settingsProvider.notifier).setRadius(10);
      expect(await ids(), ['demo', 'mid']);
      c.read(settingsProvider.notifier).setShowDemoListings(false);
      expect(await ids(), ['mid']);
      c.read(settingsProvider.notifier).setShowDemoListings(true);
      c.read(settingsProvider.notifier).setRadius(2);
      expect(await ids(), ['demo']);
    });

    test('drop-off repo is rebuilt with the new radius', () async {
      final queries = <String>[];
      final client = http_testing.MockClient((req) async {
        queries.add(req.bodyFields['data']!);
        return http.Response('{"elements": []}', 200);
      });
      final c = make(
        settings: const AppSettings(searchRadiusKm: 2),
        client: client,
      );
      var repo = await c.read(dropOffRepoProvider.future);
      await repo.nearest('battery_lithium', _lat, _lng);
      expect(queries.last, contains('around:2000,'));

      c.read(settingsProvider.notifier).setRadius(25);
      repo = await c.read(dropOffRepoProvider.future);
      await repo.nearest('battery_lithium', _lat, _lng);
      expect(queries.last, contains('around:25000,'));
      expect(repo.radiusMeters, 25000);
    });

    test(
      'scanCacheProvider reads and writes only while history is on',
      () async {
        final raw = InMemoryScanCache();
        final c = make(
          settings: const AppSettings(saveScanHistory: false),
          rawCache: raw,
        );
        final cache = c.read(scanCacheProvider);
        await cache.put('a', _scan('x', ItemKind.hazardous));
        expect(await raw.recent(), isEmpty);
        expect(await cache.recent(), isEmpty);

        c.read(settingsProvider.notifier).setSaveScanHistory(true);
        await c
            .read(scanCacheProvider)
            .put('a', _scan('x', ItemKind.hazardous));
        expect(await raw.recent(), hasLength(1));
        expect(await c.read(scanCacheProvider).hazardousScanCount(), 1);

        c.read(settingsProvider.notifier).setSaveScanHistory(false);
        expect(await c.read(scanCacheProvider).get('a'), isNull);
        expect(await c.read(scanCacheProvider).hazardousScanCount(), 0);
      },
    );

    test('scanApiProvider never uploads while identifyWithAi is off', () async {
      var posts = 0;
      final client = http_testing.MockClient((req) async {
        posts++;
        return http.Response(jsonEncode(_goodBody()), 200);
      });
      final c = make(
        settings: const AppSettings(identifyWithAi: false),
        client: client,
        rawCache: InMemoryScanCache(),
      );
      final api = await c.read(scanApiProvider.future);
      final out = await api.identify(_jpeg());
      expect(out.failure, ScanFailure.unrecognized);
      expect(await api.recipes('Bananas', 1), isEmpty);
      expect(posts, 0);

      // Flipping the switch on the live notifier takes effect without
      // rebuilding the api.
      c.read(settingsProvider.notifier).setIdentifyWithAi(true);
      expect((await api.identify(_jpeg())).result, isNotNull);
      expect(posts, 1);
    });

    test(
      'an empty scan cache gives the summary a zero hazardous denominator',
      () async {
        final c = make(
          settings: const AppSettings(saveScanHistory: false),
          rawCache: InMemoryScanCache(),
        );
        final repo = InMemoryDiversionRepo(
          scanCache: c.read(scanCacheProvider),
        );
        await repo.log(tier: Tier.toss, rule: rules.byId('battery_lithium')!);
        final s = await repo.summary();
        expect(s.hazardousSentToDropOff, 1);
        expect(s.hazardousScanned, 0);
      },
    );

    group('impact summary refresh', () {
      late Directory dir;

      setUpAll(() {
        dir = Directory.systemTemp.createTempSync('second_look_wiring');
        databaseFactory = databaseFactoryFfi;
      });

      tearDownAll(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      Future<ProviderContainer> real(ScanCache raw) async {
        SharedPreferences.setMockInitialValues({});
        await databaseFactoryFfi.setDatabasesPath(
          Directory.systemTemp.createTempSync('sl_db').path,
        );
        return make(rawCache: raw);
      }

      test('clearAll empties the log and refreshes the summary', () async {
        final c = await real(InMemoryScanCache());
        c.listen(diversionSummaryProvider, (_, _) {});
        await c.read(diversionLoggerProvider)(
          Tier.toss,
          rules.byId('battery_lithium')!,
        );
        expect((await c.read(diversionSummaryProvider.future)).total, 1);

        await c.read(diversionRepoProvider).clearAll();
        expect((await c.read(diversionSummaryProvider.future)).total, 0);
      });

      test(
        'clearing the scan cache refreshes the hazardous denominator',
        () async {
          final raw = InMemoryScanCache();
          await raw.put('a', _scan('x', ItemKind.hazardous));
          final c = await real(raw);
          c.listen(diversionSummaryProvider, (_, _) {});
          expect(
            (await c.read(diversionSummaryProvider.future)).hazardousScanned,
            1,
          );

          await c.read(scanCacheProvider).clear();
          expect(await raw.recent(), isEmpty);
          expect(
            (await c.read(diversionSummaryProvider.future)).hazardousScanned,
            0,
          );
        },
      );
    });
  });
}

class _NullSettingsRepo extends SettingsRepo {
  @override
  Future<void> save(AppSettings s) async {}

  @override
  Future<void> clear() async {}
}
