import 'dart:async';

import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/decision_engine.dart';
import '../core/disposal_rules.dart';
import '../core/models.dart';
import 'scan_cache.dart';

/// What the Impact screen shows: counts per tier, estimated kg and CO2e, and
/// the inputs of the hazardous-items success metric.
class DiversionSummary {
  const DiversionSummary({
    required this.itemsByTier,
    required this.kg,
    required this.co2eKg,
    required this.hazardousSentToDropOff,
    required this.hazardousScanned,
    this.history = const [],
  });

  /// Nothing logged yet.
  const DiversionSummary.empty({this.hazardousScanned = 0})
    : itemsByTier = const {Tier.use: 0, Tier.give: 0, Tier.toss: 0},
      kg = 0,
      co2eKg = 0,
      hazardousSentToDropOff = 0,
      history = const [];

  /// Always has a key for every [Tier].
  final Map<Tier, int> itemsByTier;
  final double kg;

  /// Estimate: rule CO2e scaled by [kTierCo2eFactor].
  final double co2eKg;

  /// Logged TOSS diversions whose rule kind is hazardous. Non-hazardous toss
  /// items (compost, for example) are not counted.
  final int hazardousSentToDropOff;

  /// Distinct hazardous images in the scan cache ([ScanCache.hazardousScanCount]).
  final int hazardousScanned;

  /// The tier of every logged diversion, oldest first.
  final List<Tier> history;

  int get total => itemsByTier.values.fold(0, (a, b) => a + b);
}

/// Local diversion log. The local store is the source of truth for the Impact
/// screen so it works offline; Supabase only receives a best-effort mirror.
abstract class DiversionRepo {
  /// Records one diversion. Writes locally first, then mirrors to Supabase
  /// without waiting. Mirror failures never reach the caller.
  Future<void> log({required Tier tier, required DisposalRule rule});

  Future<DiversionSummary> summary();

  /// Deletes every local diversion row. The Supabase mirror is anonymous and
  /// keyed by a random device id, and is not touched.
  Future<void> clearAll();
}

/// One row sent to the Supabase `diversions` table.
typedef DiversionMirror = Future<void> Function({
  required String deviceId,
  required Tier tier,
  required String categoryId,
  required double kg,
  required double co2eKg,
});

/// Inserts into the Supabase `diversions` table. Throws when Supabase is not
/// initialised or unreachable; [DiversionRepo] swallows that.
Future<void> mirrorToSupabase({
  required String deviceId,
  required Tier tier,
  required String categoryId,
  required double kg,
  required double co2eKg,
}) async {
  await Supabase.instance.client.from('diversions').insert({
    'device_id': deviceId,
    'tier': tier.name,
    'category_id': categoryId,
    'kg': kg,
    'co2e_kg': co2eKg,
  });
}

/// Fire-and-forget mirror shared by the implementations. Never throws,
/// synchronously or asynchronously.
void _mirrorQuietly(
  DiversionMirror mirror,
  Future<String> Function() deviceId, {
  required Tier tier,
  required String categoryId,
  required Impact impact,
}) {
  try {
    unawaited(
      Future.sync(() async {
        await mirror(
          deviceId: await deviceId(),
          tier: tier,
          categoryId: categoryId,
          kg: impact.kg,
          co2eKg: impact.co2eKg,
        );
      }).catchError((Object _) {}),
    );
  } catch (_) {
    // Best effort only.
  }
}

/// Non-persistent [DiversionRepo] for tests.
class InMemoryDiversionRepo implements DiversionRepo {
  InMemoryDiversionRepo({this.scanCache});

  final ScanCache? scanCache;

  /// Every call to [log], oldest first.
  final List<({Tier tier, DisposalRule rule})> logged = [];

  @override
  Future<void> log({required Tier tier, required DisposalRule rule}) async {
    logged.add((tier: tier, rule: rule));
  }

  @override
  Future<void> clearAll() async => logged.clear();

  @override
  Future<DiversionSummary> summary() async {
    final counts = {for (final t in Tier.values) t: 0};
    var kg = 0.0;
    var co2e = 0.0;
    var hazardous = 0;
    for (final e in logged) {
      counts[e.tier] = counts[e.tier]! + 1;
      final impact = impactFor(e.tier, e.rule);
      kg += impact.kg;
      co2e += impact.co2eKg;
      if (e.tier == Tier.toss && e.rule.kind == ItemKind.hazardous) hazardous++;
    }
    return DiversionSummary(
      itemsByTier: counts,
      kg: kg,
      co2eKg: co2e,
      hazardousSentToDropOff: hazardous,
      hazardousScanned: await scanCache?.hazardousScanCount() ?? 0,
      history: [for (final e in logged) e.tier],
    );
  }
}

/// sqflite-backed [DiversionRepo]. The database opens lazily on first use.
class SqfliteDiversionRepo implements DiversionRepo {
  /// [databaseFactory] defaults to the platform sqflite factory; tests pass
  /// the ffi factory. [path] defaults to `diversions.db` in the databases
  /// directory. [deviceId] and [mirror] feed the Supabase mirror.
  SqfliteDiversionRepo({
    DatabaseFactory? databaseFactory,
    this._path,
    required this._deviceId,
    this.mirror = mirrorToSupabase,
    this.scanCache,
  }) : _factory = databaseFactory;

  final DatabaseFactory? _factory;
  final String? _path;
  final Future<String> Function() _deviceId;
  final DiversionMirror mirror;
  final ScanCache? scanCache;
  Future<Database>? _db;

  static const _table = 'diversions';

  Future<Database> get _database => _db ??= _open().catchError((Object e) {
    // Forget a failed open so the next call retries.
    _db = null;
    throw e;
  });

  Future<Database> _open() async {
    final factory = _factory ?? databaseFactory;
    final path = _path ?? '${await factory.getDatabasesPath()}/diversions.db';
    return factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute('''
          CREATE TABLE $_table (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            tier TEXT NOT NULL,
            category_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            kg REAL NOT NULL,
            co2e_kg REAL NOT NULL,
            created_at INTEGER NOT NULL
          )
        '''),
      ),
    );
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db == null) return;
    try {
      await (await db).close();
    } catch (_) {
      // The open failed (or the database is already closed): nothing to close.
    }
  }

  @override
  Future<void> log({required Tier tier, required DisposalRule rule}) async {
    final impact = impactFor(tier, rule);
    final db = await _database;
    await db.insert(_table, {
      'tier': tier.name,
      'category_id': rule.id,
      'kind': rule.kind.name,
      'kg': impact.kg,
      'co2e_kg': impact.co2eKg,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
    _mirrorQuietly(
      mirror,
      _deviceId,
      tier: tier,
      categoryId: rule.id,
      impact: impact,
    );
  }

  @override
  Future<void> clearAll() async {
    final db = await _database;
    await db.delete(_table);
  }

  @override
  Future<DiversionSummary> summary() async {
    final db = await _database;
    final rows = await db.query(
      _table,
      columns: ['tier', 'kind', 'kg', 'co2e_kg'],
      orderBy: 'id ASC',
    );
    final counts = {for (final t in Tier.values) t: 0};
    final history = <Tier>[];
    var kg = 0.0;
    var co2e = 0.0;
    var hazardous = 0;
    for (final row in rows) {
      final tier = Tier.values.firstWhere(
        (t) => t.name == row['tier'],
        orElse: () => Tier.toss,
      );
      counts[tier] = counts[tier]! + 1;
      history.add(tier);
      kg += (row['kg']! as num).toDouble();
      co2e += (row['co2e_kg']! as num).toDouble();
      if (tier == Tier.toss && row['kind'] == ItemKind.hazardous.name) {
        hazardous++;
      }
    }
    return DiversionSummary(
      itemsByTier: counts,
      kg: kg,
      co2eKg: co2e,
      hazardousSentToDropOff: hazardous,
      hazardousScanned: await scanCache?.hazardousScanCount() ?? 0,
      history: history,
    );
  }
}
