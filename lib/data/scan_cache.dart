import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../core/models.dart';

/// Local store of usable scan results, keyed by the sha256 of the downscaled
/// image. Lets repeat scans work offline and feeds the "recent" list and the
/// hazardous-scan counter used by the success metric.
abstract class ScanCache {
  Future<ScanResult?> get(String hash);

  Future<void> put(String hash, ScanResult r);

  /// Newest first.
  Future<List<ScanResult>> recent({int limit = 10});

  /// Number of stored scans whose kind is [ItemKind.hazardous].
  Future<int> hazardousScanCount();

  /// Deletes every stored scan.
  Future<void> clear();
}

/// Honours Settings > "Save scan history". While [enabled] returns false the
/// cache neither reads nor writes: [get] misses, [put] is dropped, [recent] is
/// empty and the hazardous counter is zero. [clear] always reaches [inner], so
/// "Clear history" works whatever the switch says. [enabled] is evaluated on
/// every call, so flipping the setting needs no rebuild.
class SettingsGatedScanCache implements ScanCache {
  SettingsGatedScanCache(this.inner, this.enabled, {this.onCleared});

  final ScanCache inner;
  final bool Function() enabled;

  /// Runs after [clear] (the Impact summary's "Y" depends on this cache).
  final void Function()? onCleared;

  @override
  Future<ScanResult?> get(String hash) async =>
      enabled() ? inner.get(hash) : null;

  @override
  Future<void> put(String hash, ScanResult r) async {
    if (enabled()) await inner.put(hash, r);
  }

  @override
  Future<List<ScanResult>> recent({int limit = 10}) async =>
      enabled() ? inner.recent(limit: limit) : const [];

  @override
  Future<int> hazardousScanCount() async =>
      enabled() ? inner.hazardousScanCount() : 0;

  @override
  Future<void> clear() async {
    await inner.clear();
    onCleared?.call();
  }
}

/// Non-persistent cache for tests and as a fallback when sqflite is not
/// available.
class InMemoryScanCache implements ScanCache {
  // Insertion ordered; re-putting a hash moves it to the newest position.
  final Map<String, ScanResult> _entries = {};

  @override
  Future<ScanResult?> get(String hash) async => _entries[hash];

  @override
  Future<void> put(String hash, ScanResult r) async {
    _entries.remove(hash);
    _entries[hash] = r;
  }

  @override
  Future<List<ScanResult>> recent({int limit = 10}) async =>
      _entries.values.toList().reversed.take(limit).toList();

  @override
  Future<int> hazardousScanCount() async =>
      _entries.values.where((r) => r.kind == ItemKind.hazardous).length;

  @override
  Future<void> clear() async => _entries.clear();
}

/// sqflite-backed [ScanCache]. The database opens lazily on first use.
class SqfliteScanCache implements ScanCache {
  /// [databaseFactory] defaults to the platform sqflite factory; tests pass
  /// the ffi factory. [path] defaults to `scan_cache.db` in the databases
  /// directory.
  SqfliteScanCache({DatabaseFactory? databaseFactory, this._path})
    : _factory = databaseFactory;

  final DatabaseFactory? _factory;
  final String? _path;
  Future<Database>? _db;

  static const _table = 'scans';

  Future<Database> get _database => _db ??= _open();

  Future<Database> _open() async {
    final factory = _factory ?? databaseFactory;
    final path = _path ?? '${await factory.getDatabasesPath()}/scan_cache.db';
    return factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute('''
          CREATE TABLE $_table (
            hash TEXT PRIMARY KEY,
            result_json TEXT NOT NULL,
            kind TEXT NOT NULL,
            created_at INTEGER NOT NULL
          )
        '''),
      ),
    );
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null) await (await db).close();
  }

  @override
  Future<ScanResult?> get(String hash) async {
    final db = await _database;
    final rows = await db.query(
      _table,
      columns: ['result_json'],
      where: 'hash = ?',
      whereArgs: [hash],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _decode(rows.first['result_json']! as String);
  }

  @override
  Future<void> put(String hash, ScanResult r) async {
    final db = await _database;
    await db.insert(_table, {
      'hash': hash,
      'result_json': jsonEncode(r.toJson()),
      'kind': r.kind.name,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<List<ScanResult>> recent({int limit = 10}) async {
    final db = await _database;
    final rows = await db.query(
      _table,
      columns: ['result_json'],
      orderBy: 'created_at DESC, rowid DESC',
      limit: limit,
    );
    return [for (final row in rows) _decode(row['result_json']! as String)];
  }

  @override
  Future<int> hazardousScanCount() async {
    final db = await _database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM $_table WHERE kind = ?',
      [ItemKind.hazardous.name],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  @override
  Future<void> clear() async {
    final db = await _database;
    await db.delete(_table);
  }

  ScanResult _decode(String json) =>
      ScanResult.fromJson(jsonDecode(json) as Map<String, dynamic>);
}
