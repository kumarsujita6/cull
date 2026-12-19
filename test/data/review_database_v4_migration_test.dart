import 'dart:io';
import 'dart:typed_data';

import 'package:cull/data/models/review_status.dart';
import 'package:cull/data/repositories/review_database.dart';
import 'package:cull/intelligence/models/analysis_result.dart';
import 'package:cull/intelligence/models/cull_badge.dart';
import 'package:cull/intelligence/models/preference_weight.dart';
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
    tempDir = await Directory.systemTemp.createTemp('cull_v4_migration_test_');
    dbPath = p.join(tempDir.path, 'cull_reviews.db');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('upgrades SQLite v1 -> v4 preserving prior rows, embedding BLOBs, and preference weights CRUD', () async {
    // Seed v1 database with reviewed_media and cleanup_history.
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
      'media_id': 'kept-v1-row',
      'status': ReviewStatus.kept.dbValue,
      'size_bytes': 99999,
      'reviewed_at': 1700000000000,
    });
    await v1Db.insert('cleanup_history', <String, Object>{
      'deleted_count': 15,
      'freed_bytes': 88000000,
      'completed_at': 1700000005000,
    });
    await v1Db.close();

    // Re-open with ReviewDatabase v4 -> executes v1 -> v2 -> v3 -> v4 migration.
    final reviewDb = ReviewDatabase(
      databasePath: dbPath,
      databaseFactory: databaseFactoryFfi,
    );
    addTearDown(reviewDb.close);

    // v1 data intact.
    expect(await reviewDb.getKeptMediaIds(), <String>{'kept-v1-row'});
    expect((await reviewDb.getLifetimeStats()).totalCleared, 15);

    // v3 progression intact.
    await reviewDb.updateBestCombo(20);
    expect((await reviewDb.getProgressionStats()).bestCombo, 20);

    // Verify v4 indexes exist.
    final rawDb = await reviewDb.database;
    final indexes = await rawDb.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='index' AND tbl_name='media_analysis'",
    );
    final indexNames = indexes.map((row) => row['name'] as String).toSet();
    expect(
      indexNames,
      containsAll(<String>{
        ReviewDatabase.indexAnalysisScore,
        ReviewDatabase.indexAnalysisBurst,
        ReviewDatabase.indexAnalysisSemanticCluster,
        ReviewDatabase.indexAnalysisZone,
      }),
    );

    // Verify Int8List embedding BLOB + neural columns round-trip.
    final embedding = Int8List.fromList(<int>[-127, -10, 0, 42, 127, 64, -5, 19]);
    final analysis = AnalysisResult(
      mediaId: 'neural-1',
      modifiedAt: 1700000100000,
      dHash: 777,
      laplacianVar: 165.0,
      meanLuma: 128.0,
      stdLuma: 40.0,
      cullScore: 78,
      primaryBadge: CullBadge.weakerLookalike,
      tierCompleted: 2,
      analyzedAt: 1700000200000,
      embeddingVec: embedding,
      semanticClusterId: 'sem_100_neural-0',
      isClusterBest: false,
      clusterBestMediaId: 'neural-0',
      sceneLabels: const <String>['food', 'table'],
      memeScore: 0.12,
      personalDelta: -3,
      aiZone: AiZone.smartSuggest,
    );

    await reviewDb.upsertAnalysisBatch(<AnalysisResult>[analysis]);
    final fetched = await reviewDb.getAnalysesForIds(const <String>['neural-1']);
    final roundTripped = fetched['neural-1'];
    expect(roundTripped, analysis);
    expect(roundTripped?.embeddingVec, orderedEquals(embedding));
    expect(roundTripped?.semanticClusterId, 'sem_100_neural-0');
    expect(roundTripped?.clusterBestMediaId, 'neural-0');
    expect(roundTripped?.sceneLabels, <String>['food', 'table']);
    expect(roundTripped?.aiZone, AiZone.smartSuggest);

    // Verify user_preference_weights CRUD.
    const prefDog = PreferenceWeight(
      featureKey: 'label:dog',
      weight: -6.0,
      rescues: 2,
      manualTrashes: 0,
      updatedAt: 1700000300000,
    );
    await reviewDb.upsertPreferenceWeights(const <PreferenceWeight>[prefDog]);
    final loadedWeights = await reviewDb.getAllPreferenceWeights();
    expect(loadedWeights['label:dog'], prefDog);

    await reviewDb.clearPreferenceWeights();
    expect(await reviewDb.getAllPreferenceWeights(), isEmpty);
  });
}
