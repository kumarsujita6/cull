import 'package:cull/data/models/media_item.dart';
import 'package:cull/data/models/review_status.dart';
import 'package:cull/features/deck/deck_controller.dart';
import 'package:cull/intelligence/models/analysis_result.dart';
import 'package:cull/intelligence/models/cull_badge.dart';
import 'package:cull/intelligence/models/tier2_signals.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';

AnalysisResult _analysis({
  required String id,
  required int modifiedAt,
  required int score,
  CullBadge badge = CullBadge.none,
  int tierCompleted = 1,
  double laplacianVar = 100,
  double meanLuma = 128,
  double stdLuma = 40,
}) {
  return AnalysisResult(
    mediaId: id,
    modifiedAt: modifiedAt,
    dHash: id.hashCode,
    laplacianVar: laplacianVar,
    meanLuma: meanLuma,
    stdLuma: stdLuma,
    cullScore: score,
    primaryBadge: badge,
    tierCompleted: tierCompleted,
    analyzedAt: modifiedAt,
  );
}

void main() {
  const album = MediaAlbum(
    id: 'all',
    name: 'Camera',
    assetCount: 4,
    isAll: true,
  );

  late List<MediaItem> items;
  late FakeGalleryRepository gallery;
  late FakeReviewStore store;
  late FakeMlSignalProvider mlProvider;
  late ProviderContainer container;

  setUp(() async {
    items = <MediaItem>[
      MediaItem(
        id: 'doc',
        sizeBytes: 3 * 1024 * 1024,
        width: 3000,
        height: 4000,
        createdAt: DateTime(2026, 12, 18),
        albumId: 'all',
        albumName: 'Screenshots',
      ),
      MediaItem(
        id: 'junk1',
        sizeBytes: 5 * 1024 * 1024,
        width: 3000,
        height: 4000,
        createdAt: DateTime(2026, 12, 15),
        albumId: 'all',
        albumName: 'Camera',
      ),
      MediaItem(
        id: 'junk2',
        sizeBytes: 4 * 1024 * 1024,
        width: 3000,
        height: 4000,
        createdAt: DateTime(2026, 12, 16),
        albumId: 'all',
        albumName: 'Camera',
      ),
      MediaItem(
        id: 'junk3',
        sizeBytes: 2 * 1024 * 1024,
        width: 3000,
        height: 4000,
        createdAt: DateTime(2026, 12, 17),
        albumId: 'all',
        albumName: 'Camera',
      ),
      MediaItem(
        id: 'neutral',
        sizeBytes: 3 * 1024 * 1024,
        width: 3000,
        height: 4000,
        createdAt: DateTime(2026, 12, 19),
        albumId: 'all',
        albumName: 'Camera',
      ),
    ];

    gallery = FakeGalleryRepository(
      albums: const <MediaAlbum>[album],
      mediaByAlbum: <String, List<MediaItem>>{'all': items},
    );
    store = FakeReviewStore();
    await store.upsertAnalysisBatch(<AnalysisResult>[
      _analysis(
        id: 'doc',
        modifiedAt: items[0].modifiedAtMs,
        score: 15,
        badge: CullBadge.possibleDocument,
        tierCompleted: 2,
      ),
      _analysis(
        id: 'junk1',
        modifiedAt: items[1].modifiedAtMs,
        score: 95,
        badge: CullBadge.darkPocketShot,
        tierCompleted: 2,
      ),
      _analysis(
        id: 'junk2',
        modifiedAt: items[2].modifiedAtMs,
        score: 88,
        badge: CullBadge.duplicate,
        tierCompleted: 2,
      ),
      _analysis(
        id: 'junk3',
        modifiedAt: items[3].modifiedAtMs,
        score: 82,
        badge: CullBadge.blurry,
        laplacianVar: 20,
        tierCompleted: 2,
      ),
      _analysis(
        id: 'neutral',
        modifiedAt: items[4].modifiedAtMs,
        score: 50,
        badge: CullBadge.none,
        tierCompleted: 1,
        laplacianVar: 180,
      ),
    ]);

    mlProvider = FakeMlSignalProvider(
      signalsById: const <String, Tier2Signals>{
        'neutral': Tier2Signals(
          faceCount: 1,
          eyesOpenProb: 0.92,
          smileProb: 0.88,
        ),
      },
    );

    container = ProviderContainer(
      overrides: [
        galleryRepositoryProvider.overrideWithValue(gallery),
        reviewStoreProvider.overrideWithValue(store),
        mlSignalProvider.overrideWithValue(mlProvider),
        galleryIndexerProvider.overrideWithValue(
          createNoopIndexer(gallery: gallery, store: store),
        ),
      ],
    );

    await container.read(deckControllerProvider.notifier).initialize();
  });

  tearDown(() {
    container.dispose();
  });

  DeckController controller() =>
      container.read(deckControllerProvider.notifier);
  DeckState readState() => container.read(deckControllerProvider);

  test('Smart Purge sorts high junk first and pushes possibleDocument to bottom', () async {
    await controller().flushPendingWrites();
    expect(
      readState().deck.map((item) => item.id).toList(),
      <String>['junk1', 'junk2', 'junk3', 'neutral', 'doc'],
    );

    controller().toggleSortMode();
    expect(readState().sortMode, DeckSortMode.newestFirst);
    expect(
      readState().deck.map((item) => item.id).toList(),
      <String>['neutral', 'doc', 'junk3', 'junk2', 'junk1'],
    );
  });

  test('lazy Tier 2 enrichment updates score/badge and skips when Smart ML Boost is off', () async {
    await controller().enrichUpcomingTier2();
    await controller().flushPendingWrites();

    final enriched = readState().deck.firstWhere((item) => item.id == 'neutral');
    expect(enriched.analysis?.tierCompleted, 2);
    expect(enriched.analysis?.primaryBadge, CullBadge.greatPortrait);
    expect(enriched.analysis?.cullScore, 5); // 50 - 10 (sharp) - 35 (greatPortrait)
    expect(mlProvider.analyzedIds, contains('neutral'));

    // Disable ML Boost and verify a fresh Tier 1 photo is skipped.
    mlProvider.analyzedIds.clear();
    await controller().setSmartMlBoost(false);
    expect(store.preferences['smart_ml_boost'], 'false');

    await store.upsertAnalysisBatch(<AnalysisResult>[
      _analysis(
        id: 'neutral',
        modifiedAt: items[4].modifiedAtMs,
        score: 50,
        tierCompleted: 1,
      ),
    ]);
    await controller().selectAlbum(album);
    await controller().enrichUpcomingTier2();
    expect(mlProvider.analyzedIds, isEmpty);
  });

  test('Quick Sweep stages ONLY >= 80 junk items and supports Undo and Rescue', () async {
    expect(readState().canQuickSweep, isTrue);
    expect(readState().quickSweepCount, 3);
    expect(readState().quickSweepBytes, 11 * 1024 * 1024);

    final swept = controller().quickSweepStageJunk();
    expect(swept.map((item) => item.id).toList(), <String>['junk1', 'junk2', 'junk3']);
    expect(readState().stagedCount, 3);
    expect(readState().deck.map((item) => item.id).toList(), <String>['neutral', 'doc']);
    expect(gallery.moveToTrashCallCount, 0);

    // Rescue junk2 from Trash Tray back to top of deck.
    controller().rescueFromTray(items[2]);
    expect(readState().stagedCount, 2);
    expect(readState().currentCard?.id, 'junk2');

    // Undo restores next swept item (junk1).
    await controller().undo();
    expect(readState().stagedCount, 1);
    expect(readState().currentCard?.id, 'junk1');
  });

  test('reindexGalleryAnalysis clears media_analysis while preserving kept photos', () async {
    await store.markMedia('doc', ReviewStatus.kept, items[0].sizeBytes);
    expect(await store.getIndexedAnalysisCount(), 5);

    await controller().reindexGalleryAnalysis();
    await controller().flushPendingWrites();

    expect(await store.getIndexedAnalysisCount(), 0);
    expect(await store.getKeptMediaIds(), <String>{'doc'});
    expect(readState().indexedPhotoCount, 0);
  });
}
