import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/core/models.dart';
import 'package:second_look/data/diversion_repo.dart';
import 'package:second_look/data/scan_cache.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fakes.dart';

class _Row {
  _Row(this.deviceId, this.tier, this.categoryId, this.kg, this.co2eKg);
  final String deviceId;
  final Tier tier;
  final String categoryId;
  final double kg;
  final double co2eKg;
}

void main() {
  sqfliteFfiInit();
  final rules = loadRuleBook();
  final battery = rules.byId('battery_lithium')!; // hazardous 0.05 kg, 0.2 co2e
  final scraps = rules.byId('food_scraps')!; // food 0.25 kg, 0.13 co2e
  final textile = rules.byId('textile')!; // object 0.4 kg, 1.3 co2e

  late List<_Row> mirrored;
  late Object? mirrorError;

  setUp(() {
    mirrored = [];
    mirrorError = null;
  });

  SqfliteDiversionRepo newRepo({ScanCache? cache}) => SqfliteDiversionRepo(
    databaseFactory: databaseFactoryFfi,
    path: inMemoryDatabasePath,
    deviceId: () async => 'dev-1',
    scanCache: cache,
    mirror:
        ({
          required deviceId,
          required tier,
          required categoryId,
          required kg,
          required co2eKg,
        }) async {
          if (mirrorError != null) throw mirrorError!;
          mirrored.add(_Row(deviceId, tier, categoryId, kg, co2eKg));
        },
  );

  group('SqfliteDiversionRepo', () {
    test('summary on empty log returns zeros', () async {
      final repo = newRepo();
      addTearDown(repo.close);
      final s = await repo.summary();
      expect(s.total, 0);
      expect(s.kg, 0);
      expect(s.co2eKg, 0);
      expect(s.itemsByTier, {Tier.use: 0, Tier.give: 0, Tier.toss: 0});
      expect(s.hazardousSentToDropOff, 0);
      expect(s.hazardousScanned, 0);
      expect(s.history, isEmpty);
    });

    test('log then summary reflects tier counts, kg, and co2e using tier '
        'factors', () async {
      final repo = newRepo();
      addTearDown(repo.close);
      await repo.log(tier: Tier.use, rule: textile); // 0.4 kg, 1.3 * 1.0
      await repo.log(tier: Tier.give, rule: textile); // 0.4 kg, 1.3 * 0.8
      await repo.log(tier: Tier.toss, rule: battery); // 0.05 kg, 0.2 * 0.3
      await repo.log(tier: Tier.toss, rule: battery);
      final s = await repo.summary();
      expect(s.itemsByTier, {Tier.use: 1, Tier.give: 1, Tier.toss: 2});
      expect(s.total, 4);
      expect(s.kg, closeTo(0.4 + 0.4 + 0.05 + 0.05, 1e-9));
      expect(
        s.co2eKg,
        closeTo(1.3 * 1.0 + 1.3 * 0.8 + 2 * (0.2 * 0.3), 1e-9),
      );
      expect(s.history, [Tier.use, Tier.give, Tier.toss, Tier.toss]);
    });

    test('hazardous toss counted, non-hazardous toss and other tiers not',
        () async {
      final repo = newRepo();
      addTearDown(repo.close);
      await repo.log(tier: Tier.toss, rule: battery);
      await repo.log(tier: Tier.toss, rule: scraps); // compost: not hazardous
      await repo.log(tier: Tier.toss, rule: textile);
      await repo.log(tier: Tier.give, rule: battery); // not a toss
      final s = await repo.summary();
      expect(s.itemsByTier[Tier.toss], 3);
      expect(s.hazardousSentToDropOff, 1);
    });

    test('hazardousScanned comes from the scan cache', () async {
      final cache = InMemoryScanCache();
      await cache.put('a', batteryScan);
      await cache.put('b', batteryScan);
      final repo = newRepo(cache: cache);
      addTearDown(repo.close);
      expect((await repo.summary()).hazardousScanned, 2);
    });

    test('log mirrors to the diversions table with the device id', () async {
      final repo = newRepo();
      addTearDown(repo.close);
      await repo.log(tier: Tier.give, rule: textile);
      await pumpEventQueue();
      expect(mirrored, hasLength(1));
      final row = mirrored.single;
      expect(row.deviceId, 'dev-1');
      expect(row.tier, Tier.give);
      expect(row.categoryId, 'textile');
      expect(row.kg, 0.4);
      expect(row.co2eKg, closeTo(1.3 * 0.8, 1e-9));
    });

    test('log succeeds locally even when the Supabase insert throws',
        () async {
      mirrorError = StateError('offline');
      final repo = newRepo();
      addTearDown(repo.close);
      await repo.log(tier: Tier.toss, rule: battery);
      await pumpEventQueue();
      expect((await repo.summary()).total, 1);
    });

    test('log succeeds when the mirror throws synchronously', () async {
      final repo = SqfliteDiversionRepo(
        databaseFactory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        deviceId: () async => throw StateError('no device id'),
      );
      addTearDown(repo.close);
      await repo.log(tier: Tier.toss, rule: battery);
      await pumpEventQueue();
      expect((await repo.summary()).total, 1);
    });

    test('log does not wait for a slow mirror', () async {
      final gate = Completer<void>();
      final repo = SqfliteDiversionRepo(
        databaseFactory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        deviceId: () async => 'dev-1',
        mirror:
            ({
              required deviceId,
              required tier,
              required categoryId,
              required kg,
              required co2eKg,
            }) => gate.future,
      );
      addTearDown(repo.close);
      await repo.log(tier: Tier.toss, rule: battery).timeout(
        const Duration(seconds: 2),
      );
      gate.complete();
    });

    test('a failed open is retried on the next call, and close() is quiet',
        () async {
      var attempts = 0;
      final repo = SqfliteDiversionRepo(
        databaseFactory: _FlakyFactory(() => attempts++ == 0),
        path: inMemoryDatabasePath,
        deviceId: () async => 'dev-1',
      );
      await expectLater(repo.summary(), throwsA(isA<StateError>()));
      await repo.close(); // would rethrow the open error without the guard
      await repo.log(tier: Tier.toss, rule: battery);
      expect((await repo.summary()).total, 1);
      expect(attempts, 2);
      await repo.close();
    });

    test('default Supabase mirror (not initialised) never reaches the caller',
        () async {
      final repo = SqfliteDiversionRepo(
        databaseFactory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        deviceId: () async => 'dev-1',
      );
      addTearDown(repo.close);
      await repo.log(tier: Tier.use, rule: textile);
      await pumpEventQueue();
      expect((await repo.summary()).total, 1);
    });
  });

  group('InMemoryDiversionRepo', () {
    test('counts like the real repo', () async {
      final repo = InMemoryDiversionRepo();
      expect((await repo.summary()).total, 0);
      await repo.log(tier: Tier.toss, rule: battery);
      await repo.log(tier: Tier.toss, rule: scraps);
      final s = await repo.summary();
      expect(s.itemsByTier[Tier.toss], 2);
      expect(s.hazardousSentToDropOff, 1);
      expect(s.co2eKg, closeTo(0.2 * 0.3 + 0.13 * 0.3, 1e-9));
    });
  });
}

/// Fails the first [openDatabase] when [failNow] returns true, then delegates
/// to the ffi factory.
class _FlakyFactory implements DatabaseFactory {
  _FlakyFactory(this.failNow);

  final bool Function() failNow;

  @override
  Future<Database> openDatabase(
    String path, {
    OpenDatabaseOptions? options,
  }) async {
    if (failNow()) throw StateError('cannot open');
    return databaseFactoryFfi.openDatabase(path, options: options);
  }

  // Only openDatabase is used when a path is given.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
