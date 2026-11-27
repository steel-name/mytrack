import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/tracking_models.dart';

class OfflineQueueDb {
  static const _dbName = 'mytrack_offline_queue.db';
  static const _tableQueue = 'location_queue';
  static const _tableSyncLogs = 'sync_logs';

  Database? _db;

  Future<Database> _open() async {
    if (_db != null) return _db!;
    final dbPath = p.join(await getDatabasesPath(), _dbName);
    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_tableQueue (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            idempotency_key TEXT NOT NULL UNIQUE,
            latitude REAL NOT NULL,
            longitude REAL NOT NULL,
            accuracy REAL,
            altitude REAL,
            speed REAL,
            heading REAL,
            recorded_at TEXT NOT NULL,
            retry_count INTEGER NOT NULL DEFAULT 0,
            next_retry_at_ms INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE INDEX idx_queue_recorded_at ON $_tableQueue (recorded_at ASC)
        ''');
        await db.execute('''
          CREATE TABLE $_tableSyncLogs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            message TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  Future<void> enqueue(LocationPointPayload point) async {
    final db = await _open();
    await db.insert(
      _tableQueue,
      point.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<List<LocationPointPayload>> fetchReadyBatch({int limit = 50}) async {
    final db = await _open();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final rows = await db.query(
      _tableQueue,
      where: 'next_retry_at_ms <= ?',
      whereArgs: [nowMs],
      orderBy: 'recorded_at ASC',
      limit: limit,
    );
    return rows.map(LocationPointPayload.fromDbMap).toList();
  }

  Future<void> deleteByIds(List<int> ids) async {
    if (ids.isEmpty) return;
    final db = await _open();
    final placeholders = List.filled(ids.length, '?').join(',');
    await db.delete(_tableQueue, where: 'id IN ($placeholders)', whereArgs: ids);
  }

  Future<void> markRetryFailed(List<LocationPointPayload> points, int nextRetryAtMs) async {
    final db = await _open();
    final batch = db.batch();
    for (final pt in points) {
      if (pt.localId == null) continue;
      batch.update(
        _tableQueue,
        {
          'retry_count': pt.retryCount + 1,
          'next_retry_at_ms': nextRetryAtMs,
        },
        where: 'id = ?',
        whereArgs: [pt.localId],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<int> pendingCount() async {
    final db = await _open();
    final result = await db.rawQuery('SELECT COUNT(*) AS cnt FROM $_tableQueue');
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<void> logSyncFailure(String message) async {
    final db = await _open();
    await db.insert(_tableSyncLogs, {
      'message': message,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }
}
