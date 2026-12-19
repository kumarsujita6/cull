import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/media_item.dart';
import '../models/review_status.dart';
import '../models/session_summary.dart';

abstract class ReviewStore {
  Future<Set<String>> getKeptMediaIds();

  Future<Set<String>> getReviewedMediaIds();

  Future<void> markMedia(
    String mediaId,
    ReviewStatus status,
    int sizeBytes, {
    DateTime? reviewedAt,
  });

  Future<void> markMediaBatch(
    List<MediaItem> items,
    ReviewStatus status, {
    DateTime? reviewedAt,
  });

  Future<void> deleteReviewedMedia(String mediaId);

  Future<void> recordCleanup({
    required int deletedCount,
    required int freedBytes,
    DateTime? completedAt,
  });

  Future<LifetimeStats> getLifetimeStats();

  Future<void> resetReviewedHistory();
}

class ReviewDatabase implements ReviewStore {
  ReviewDatabase({this._database});

  static const String _dbName = 'cull_reviews.db';
  static const int _dbVersion = 1;

  static const String tableReviewedMedia = 'reviewed_media';
  static const String tableCleanupHistory = 'cleanup_history';

  Database? _database;

  Future<Database> get database async {
    final existing = _database;
    if (existing != null) {
      return existing;
    }
    final dbPath = p.join(await getDatabasesPath(), _dbName);
    final opened = await openDatabase(
      dbPath,
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $tableReviewedMedia (
            media_id TEXT PRIMARY KEY,
            status TEXT NOT NULL,
            size_bytes INTEGER NOT NULL,
            reviewed_at INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE $tableCleanupHistory (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            deleted_count INTEGER NOT NULL,
            freed_bytes INTEGER NOT NULL,
            completed_at INTEGER NOT NULL
          )
        ''');
      },
    );
    _database = opened;
    return opened;
  }

  @override
  Future<Set<String>> getKeptMediaIds() async {
    final db = await database;
    final rows = await db.query(
      tableReviewedMedia,
      columns: const <String>['media_id'],
      where: 'status = ?',
      whereArgs: <Object>[ReviewStatus.kept.dbValue],
    );
    return rows.map((row) => row['media_id']! as String).toSet();
  }

  @override
  Future<Set<String>> getReviewedMediaIds() async {
    final db = await database;
    final rows = await db.query(
      tableReviewedMedia,
      columns: const <String>['media_id'],
    );
    return rows.map((row) => row['media_id']! as String).toSet();
  }

  @override
  Future<void> markMedia(
    String mediaId,
    ReviewStatus status,
    int sizeBytes, {
    DateTime? reviewedAt,
  }) async {
    final db = await database;
    await db.insert(
      tableReviewedMedia,
      <String, Object>{
        'media_id': mediaId,
        'status': status.dbValue,
        'size_bytes': sizeBytes,
        'reviewed_at': (reviewedAt ?? DateTime.now()).millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> markMediaBatch(
    List<MediaItem> items,
    ReviewStatus status, {
    DateTime? reviewedAt,
  }) async {
    if (items.isEmpty) {
      return;
    }
    final db = await database;
    final timestamp = (reviewedAt ?? DateTime.now()).millisecondsSinceEpoch;
    final batch = db.batch();
    for (final item in items) {
      batch.insert(
        tableReviewedMedia,
        <String, Object>{
          'media_id': item.id,
          'status': status.dbValue,
          'size_bytes': item.sizeBytes,
          'reviewed_at': timestamp,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<void> deleteReviewedMedia(String mediaId) async {
    final db = await database;
    await db.delete(
      tableReviewedMedia,
      where: 'media_id = ?',
      whereArgs: <Object>[mediaId],
    );
  }

  @override
  Future<void> recordCleanup({
    required int deletedCount,
    required int freedBytes,
    DateTime? completedAt,
  }) async {
    final db = await database;
    await db.insert(
      tableCleanupHistory,
      <String, Object>{
        'deleted_count': deletedCount,
        'freed_bytes': freedBytes,
        'completed_at': (completedAt ?? DateTime.now()).millisecondsSinceEpoch,
      },
    );
  }

  @override
  Future<LifetimeStats> getLifetimeStats() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT
        COALESCE(SUM(deleted_count), 0) AS total_cleared,
        COALESCE(SUM(freed_bytes), 0) AS total_freed
      FROM $tableCleanupHistory
    ''');
    if (rows.isEmpty) {
      return LifetimeStats.empty;
    }
    final row = rows.first;
    final totalCleared = (row['total_cleared'] as num?)?.toInt() ?? 0;
    final totalFreedBytes = (row['total_freed'] as num?)?.toInt() ?? 0;
    return LifetimeStats(
      totalCleared: totalCleared,
      totalFreedBytes: totalFreedBytes,
    );
  }

  @override
  Future<void> resetReviewedHistory() async {
    final db = await database;
    await db.delete(tableReviewedMedia);
  }

  Future<void> close() async {
    final existing = _database;
    if (existing != null) {
      await existing.close();
      _database = null;
    }
  }
}
