import 'dart:io';

import 'package:cull/data/models/review_status.dart';
import 'package:cull/data/repositories/review_database.dart';
import 'package:cull/intelligence/models/analysis_result.dart';
import 'package:cull/intelligence/models/cull_badge.dart';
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
    tempDir = await Directory.systemTemp.createTemp('cull_v3_migration_test_');
    dbPath = p.join(tempDir.path, 'cull_reviews.db');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('upgrades SQLite v1 -> v3 preserving all prior data and persisting streak & combo', () async {
    // Seed v1 database.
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
      'media_id': 'kept-v1',
      'status': ReviewStatus.kept.dbValue,
      'size_bytes': 123456,
      'reviewed_at': 1700000000000,
    });
    await v1Db.insert('cleanup_history', <String, Object>{
      'deleted_count': 7,
      'freed_bytes': 42000000,
      'completed_at': 1700000005000,
    });
    await v1Db.close();

    // Open with v3 ReviewDatabase -> runs v1 -> v2 -> v3 upgrade.
    final reviewDb = ReviewDatabase(
      databasePath: dbPath,
      databaseFactory: databaseFactoryFfi,
    );
    addTearDown(reviewDb.close);

    expect(await reviewDb.getKeptMediaIds(), <String>{'kept-v1'});
    expect((await reviewDb.getLifetimeStats()).totalCleared, 7);

    // v2 tables work.
    await reviewDb.upsertAnalysisBatch(const <AnalysisResult>[
      AnalysisResult(
        mediaId: 'a1',
        modifiedAt: 1700000010000,
        dHash: 99,
        laplacianVar: 25,
        meanLuma: 100,
        stdLuma: 35,
        cullScore: 85,
        primaryBadge: CullBadge.blurry,
        tierCompleted: 1,
        analyzedAt: 1700000020000,
      ),
    ]);
    expect(await reviewDb.getIndexedAnalysisCount(), 1);
    await reviewDb.setPreference(ReviewDatabase.prefSmartMlBoost, 'true');
    expect(await reviewDb.getPreference(ReviewDatabase.prefSmartMlBoost), 'true');

    // v3 streak & combo progression logic.
    final day1 = DateTime(2026, 12, 18, 9);
    final p1 = await reviewDb.recordCleanupStreak(completedAt: day1);
    expect(p1.dailyStreak, 1);

    // Same day keeps streak at 1.
    final pSame = await reviewDb.recordCleanupStreak(
      completedAt: DateTime(2026, 12, 18, 22),
    );
    expect(pSame.dailyStreak, 1);

    // Next consecutive day increments to 2.
    final p2 = await reviewDb.recordCleanupStreak(
      completedAt: DateTime(2026, 12, 19, 10),
    );
    expect(p2.dailyStreak, 2);

    // Gap > 1 day resets to 1.
    final pReset = await reviewDb.recordCleanupStreak(
      completedAt: DateTime(2026, 12, 22, 10),
    );
    expect(pReset.dailyStreak, 1);

    // Best combo only moves upward.
    await reviewDb.updateBestCombo(10);
    await reviewDb.updateBestCombo(5);
    final finalProg = await reviewDb.getProgressionStats();
    expect(finalProg.bestCombo, 10);
  });
}
