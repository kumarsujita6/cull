import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../intelligence/models/analysis_result.dart';
import '../../intelligence/models/preference_weight.dart';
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

  Future<Map<String, AnalysisResult>> getAllAnalyses();

  Future<Map<String, AnalysisResult>> getAnalysesForIds(
    Iterable<String> mediaIds,
  );

  Future<void> upsertAnalysisBatch(List<AnalysisResult> results);

  Future<int> getIndexedAnalysisCount();

  Future<void> clearMediaAnalysis();

  Future<String?> getPreference(String key);

  Future<void> setPreference(String key, String value);

  Future<ProgressionStats> getProgressionStats();

  Future<ProgressionStats> recordCleanupStreak({DateTime? completedAt});

  Future<void> updateBestCombo(int combo);

  Future<Map<String, PreferenceWeight>> getAllPreferenceWeights();

  Future<void> upsertPreferenceWeights(List<PreferenceWeight> weights);

  Future<void> clearPreferenceWeights();
}

class ReviewDatabase implements ReviewStore {
  ReviewDatabase({
    this._database,
    this._databasePath,
    this._databaseFactory,
  });

  static const String _dbName = 'cull_reviews.db';
  static const int dbVersion = 4;

  static const String tableReviewedMedia = 'reviewed_media';
  static const String tableCleanupHistory = 'cleanup_history';
  static const String tableMediaAnalysis = 'media_analysis';
  static const String tableAppPreferences = 'app_preferences';
  static const String tableUserProgression = 'user_progression';
  static const String tableUserPreferenceWeights = 'user_preference_weights';

  static const String indexAnalysisScore = 'idx_analysis_score';
  static const String indexAnalysisBurst = 'idx_analysis_burst';
  static const String indexAnalysisSemanticCluster =
      'idx_analysis_semantic_cluster';
  static const String indexAnalysisZone = 'idx_analysis_zone';

  static const String prefSmartMlBoost = 'smart_ml_boost';
  static const String prefNeuralEmbeddings = 'neural_embeddings_enabled';

  final String? _databasePath;
  final DatabaseFactory? _databaseFactory;
  Database? _database;

  Future<Database> get database async {
    final existing = _database;
    if (existing != null) {
      return existing;
    }
    final factory = _databaseFactory ?? databaseFactory;
    final dbPath =
        _databasePath ?? p.join(await factory.getDatabasesPath(), _dbName);
    final opened = await factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: dbVersion,
        onCreate: (db, version) async {
          await _createV1Tables(db);
          await _createV2Tables(db);
          await _createV3Tables(db);
          await _migrateToV4(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await _createV2Tables(db);
          }
          if (oldVersion < 3) {
            await _createV3Tables(db);
          }
          if (oldVersion < 4) {
            await _migrateToV4(db);
          }
        },
      ),
    );
    _database = opened;
    return opened;
  }

  static Future<void> _createV1Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableReviewedMedia (
        media_id TEXT PRIMARY KEY,
        status TEXT NOT NULL,
        size_bytes INTEGER NOT NULL,
        reviewed_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableCleanupHistory (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        deleted_count INTEGER NOT NULL,
        freed_bytes INTEGER NOT NULL,
        completed_at INTEGER NOT NULL
      )
    ''');
  }

  static Future<void> _createV2Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableMediaAnalysis (
        media_id TEXT PRIMARY KEY,
        modified_at INTEGER NOT NULL,
        dhash INTEGER NOT NULL,
        laplacian_var REAL NOT NULL,
        mean_luma REAL NOT NULL,
        std_luma REAL NOT NULL,
        burst_group_id TEXT,
        is_burst_best INTEGER NOT NULL DEFAULT 0,
        is_duplicate INTEGER NOT NULL DEFAULT 0,
        is_heavy_hitter INTEGER NOT NULL DEFAULT 0,
        face_count INTEGER NOT NULL DEFAULT 0,
        eyes_open_prob REAL,
        smile_prob REAL,
        ocr_category TEXT NOT NULL DEFAULT 'none',
        cull_score INTEGER NOT NULL,
        primary_badge TEXT NOT NULL DEFAULT 'none',
        tier_completed INTEGER NOT NULL DEFAULT 1,
        analyzed_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS $indexAnalysisScore
      ON $tableMediaAnalysis(cull_score DESC)
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS $indexAnalysisBurst
      ON $tableMediaAnalysis(burst_group_id)
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableAppPreferences (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _createV3Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableUserProgression (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        daily_streak INTEGER NOT NULL DEFAULT 0,
        last_cleanup_date TEXT,
        best_combo INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.insert(
      tableUserProgression,
      const <String, Object?>{
        'id': 1,
        'daily_streak': 0,
        'last_cleanup_date': null,
        'best_combo': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  static Future<void> _migrateToV4(Database db) async {
    final columnsRows = await db.rawQuery(
      'PRAGMA table_info($tableMediaAnalysis)',
    );
    final existingColumns = columnsRows
        .map((row) => row['name'] as String)
        .toSet();

    Future<void> addColumnIfMissing(String name, String definition) async {
      if (!existingColumns.contains(name)) {
        await db.execute(
          'ALTER TABLE $tableMediaAnalysis ADD COLUMN $name $definition',
        );
      }
    }

    await addColumnIfMissing('embedding_vec', 'BLOB');
    await addColumnIfMissing('semantic_cluster_id', 'TEXT');
    await addColumnIfMissing('is_cluster_best', 'INTEGER NOT NULL DEFAULT 0');
    await addColumnIfMissing('cluster_best_media_id', 'TEXT');
    await addColumnIfMissing('scene_labels', 'TEXT');
    await addColumnIfMissing('meme_score', 'REAL NOT NULL DEFAULT 0.0');
    await addColumnIfMissing('personal_delta', 'INTEGER NOT NULL DEFAULT 0');
    await addColumnIfMissing('ai_zone', 'TEXT');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS $indexAnalysisSemanticCluster
      ON $tableMediaAnalysis(semantic_cluster_id)
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS $indexAnalysisZone
      ON $tableMediaAnalysis(ai_zone)
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tableUserPreferenceWeights (
        feature_key    TEXT PRIMARY KEY,
        weight         REAL NOT NULL DEFAULT 0.0,
        rescues        INTEGER NOT NULL DEFAULT 0,
        manual_trashes INTEGER NOT NULL DEFAULT 0,
        updated_at     INTEGER NOT NULL
      )
    ''');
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

  @override
  Future<Map<String, AnalysisResult>> getAllAnalyses() async {
    final db = await database;
    final rows = await db.query(tableMediaAnalysis);
    final map = <String, AnalysisResult>{};
    for (final row in rows) {
      final result = AnalysisResult.fromMap(row);
      map[result.mediaId] = result;
    }
    return map;
  }

  @override
  Future<Map<String, AnalysisResult>> getAnalysesForIds(
    Iterable<String> mediaIds,
  ) async {
    final ids = mediaIds.toList(growable: false);
    if (ids.isEmpty) {
      return const <String, AnalysisResult>{};
    }

    final db = await database;
    final map = <String, AnalysisResult>{};
    const chunkSize = 400;
    for (var start = 0; start < ids.length; start += chunkSize) {
      final end = (start + chunkSize < ids.length)
          ? start + chunkSize
          : ids.length;
      final chunk = ids.sublist(start, end);
      final placeholders = List<String>.filled(chunk.length, '?').join(',');
      final rows = await db.query(
        tableMediaAnalysis,
        where: 'media_id IN ($placeholders)',
        whereArgs: chunk,
      );
      for (final row in rows) {
        final result = AnalysisResult.fromMap(row);
        map[result.mediaId] = result;
      }
    }
    return map;
  }

  @override
  Future<void> upsertAnalysisBatch(List<AnalysisResult> results) async {
    if (results.isEmpty) {
      return;
    }
    final db = await database;
    final batch = db.batch();
    for (final result in results) {
      batch.insert(
        tableMediaAnalysis,
        result.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<int> getIndexedAnalysisCount() async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS count FROM $tableMediaAnalysis',
    );
    if (rows.isEmpty) {
      return 0;
    }
    return (rows.first['count'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<void> clearMediaAnalysis() async {
    final db = await database;
    await db.delete(tableMediaAnalysis);
  }

  @override
  Future<String?> getPreference(String key) async {
    final db = await database;
    final rows = await db.query(
      tableAppPreferences,
      columns: const <String>['value'],
      where: 'key = ?',
      whereArgs: <Object>[key],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    return rows.first['value'] as String?;
  }

  @override
  Future<void> setPreference(String key, String value) async {
    final db = await database;
    await db.insert(
      tableAppPreferences,
      <String, Object>{'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<ProgressionStats> getProgressionStats() async {
    final db = await database;
    final rows = await db.query(
      tableUserProgression,
      where: 'id = 1',
      limit: 1,
    );
    if (rows.isEmpty) {
      return ProgressionStats.empty;
    }
    final row = rows.first;
    return ProgressionStats(
      dailyStreak: (row['daily_streak'] as num?)?.toInt() ?? 0,
      lastCleanupDate: row['last_cleanup_date'] as String?,
      bestCombo: (row['best_combo'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<ProgressionStats> recordCleanupStreak({DateTime? completedAt}) async {
    final db = await database;
    final current = await getProgressionStats();
    final now = completedAt ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final todayKey = _formatDateKey(today);

    var nextStreak = 1;
    final lastKey = current.lastCleanupDate;
    if (lastKey != null && lastKey.isNotEmpty) {
      final parsed = DateTime.tryParse(lastKey);
      if (parsed != null) {
        final lastDate = DateTime(parsed.year, parsed.month, parsed.day);
        final diffDays = today.difference(lastDate).inDays;
        if (diffDays <= 0) {
          nextStreak = current.dailyStreak <= 0 ? 1 : current.dailyStreak;
        } else if (diffDays == 1) {
          nextStreak = current.dailyStreak + 1;
        } else {
          nextStreak = 1;
        }
      }
    }

    final updated = current.copyWith(
      dailyStreak: nextStreak,
      lastCleanupDate: todayKey,
    );
    await db.insert(
      tableUserProgression,
      <String, Object?>{
        'id': 1,
        'daily_streak': updated.dailyStreak,
        'last_cleanup_date': updated.lastCleanupDate,
        'best_combo': updated.bestCombo,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return updated;
  }

  @override
  Future<void> updateBestCombo(int combo) async {
    if (combo <= 0) {
      return;
    }
    final db = await database;
    final current = await getProgressionStats();
    if (combo <= current.bestCombo) {
      return;
    }
    await db.insert(
      tableUserProgression,
      <String, Object?>{
        'id': 1,
        'daily_streak': current.dailyStreak,
        'last_cleanup_date': current.lastCleanupDate,
        'best_combo': combo,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<Map<String, PreferenceWeight>> getAllPreferenceWeights() async {
    final db = await database;
    final rows = await db.query(tableUserPreferenceWeights);
    final map = <String, PreferenceWeight>{};
    for (final row in rows) {
      final entry = PreferenceWeight.fromMap(row);
      map[entry.featureKey] = entry;
    }
    return map;
  }

  @override
  Future<void> upsertPreferenceWeights(List<PreferenceWeight> weights) async {
    if (weights.isEmpty) {
      return;
    }
    final db = await database;
    final batch = db.batch();
    for (final entry in weights) {
      batch.insert(
        tableUserPreferenceWeights,
        entry.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<void> clearPreferenceWeights() async {
    final db = await database;
    await db.delete(tableUserPreferenceWeights);
  }

  static String _formatDateKey(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> close() async {
    final existing = _database;
    if (existing != null) {
      await existing.close();
      _database = null;
    }
  }
}
