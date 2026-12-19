import 'dart:io';

import 'package:cull/data/models/review_status.dart';
import 'package:cull/data/repositories/review_database.dart';
import 'package:cull/intelligence/models/analysis_result.dart';
import 'package:cull/intelligence/models/cull_badge.dart';
import 'package:cull/intelligence/models/tier2_signals.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late String dbPath;

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('cull_migration_test_');
    dbPath = p.join(tempDir.path, 'cull_reviews.db');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('upgrades SQLite v1 database to v2 preserving existing rows and enabling media_analysis', () async {
    // 1. Seed a genuine v1 database with reviewed_media and cleanup_history rows.
    final v1Db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE reviewed_media (
              media_id TEXT PRIMARY KEY,
              status TEXT NOT NULL,
              size_bytes INTEGER NOT NULL,
              reviewed_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE cleanup_history (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              deleted_count INTEGER NOT NULL,
              freed_bytes INTEGER NOT NULL,
              completed_at INTEGER NOT NULL
            )
          ''');
        },
      ),
    );
    await v1Db.insert('reviewed_media', <String, Object>{
      'media_id': 'kept-1',
      'status': ReviewStatus.kept.dbValue,
      'size_bytes': 4096000,
      'reviewed_at': 1700000000000,
    });
    await v1Db.insert('cleanup_history', <String, Object>{
      'deleted_count': 12,
      'freed_bytes': 50000000,
      'completed_at': 1700000005000,
    });
    await v1Db.close();

    // 2. Reopen via ReviewDatabase (v2) to trigger onUpgrade.
    final reviewDb = ReviewDatabase(
      databasePath: dbPath,
      databaseFactory: databaseFactoryFfi,
    );
    addTearDown(reviewDb.close);

    // Existing v1 rows remain intact.
    final keptIds = await reviewDb.getKeptMediaIds();
    expect(keptIds, <String>{'kept-1'});

    final stats = await reviewDb.getLifetimeStats();
    expect(stats.totalCleared, 12);
    expect(stats.totalFreedBytes, 50000000);

    // Verify v2 indexes exist.
    final rawDb = await reviewDb.database;
    final indexes = await rawDb.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='index' AND tbl_name='media_analysis'",
    );
    final indexNames = indexes.map((row) => row['name'] as String).toSet();
    expect(indexNames, containsAll(<String>{
      ReviewDatabase.indexAnalysisScore,
      ReviewDatabase.indexAnalysisBurst,
    }));

    // Verify signed 64-bit dHash round-trip + analysis read/write.
    const negativeSignBitHash = -4294967296123456789;
    const analysis = AnalysisResult(
      mediaId: 'photo-99',
      modifiedAt: 1700000010000,
      dHash: negativeSignBitHash,
      laplacianVar: 22.5,
      meanLuma: 15.0,
      stdLuma: 8.0,
      burstGroupId: 'burst_123_photo-99',
      isBurstBest: false,
      isDuplicate: false,
      isHeavyHitter: true,
      faceCount: 1,
      eyesOpenProb: 0.12,
      smileProb: 0.05,
      ocrCategory: OcrCategory.ephemeral,
      cullScore: 95,
      primaryBadge: CullBadge.darkPocketShot,
      tierCompleted: 2,
      analyzedAt: 1700000020000,
    );

    await reviewDb.upsertAnalysisBatch(const <AnalysisResult>[analysis]);
    expect(await reviewDb.getIndexedAnalysisCount(), 1);

    final loaded = await reviewDb.getAnalysesForIds(const <String>['photo-99']);
    expect(loaded['photo-99'], analysis);
    expect(loaded['photo-99']?.dHash, negativeSignBitHash);

    // Verify app_preferences round-trip.
    expect(await reviewDb.getPreference(ReviewDatabase.prefSmartMlBoost), isNull);
    await reviewDb.setPreference(ReviewDatabase.prefSmartMlBoost, 'false');
    expect(
      await reviewDb.getPreference(ReviewDatabase.prefSmartMlBoost),
      'false',
    );

    // Verify clearMediaAnalysis preserves reviewed_media and cleanup_history.
    await reviewDb.clearMediaAnalysis();
    expect(await reviewDb.getIndexedAnalysisCount(), 0);
    expect(await reviewDb.getKeptMediaIds(), <String>{'kept-1'});
    expect((await reviewDb.getLifetimeStats()).totalCleared, 12);
  });
}
