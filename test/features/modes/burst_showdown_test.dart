import 'package:cull/data/models/media_item.dart';
import 'package:cull/data/models/review_status.dart';
import 'package:cull/features/deck/deck_controller.dart';
import 'package:cull/intelligence/models/analysis_result.dart';
import 'package:cull/intelligence/models/cull_badge.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';

void main() {
  const album = MediaAlbum(id: 'all', name: 'Camera', assetCount: 3, isAll: true);

  test('Burst Showdown defaults to AI Best Pick, supports switching winner, and stages runner-ups', () async {
    final items = <MediaItem>[
      MediaItem(
        id: 'b1',
        sizeBytes: 4 * 1024 * 1024,
        width: 4000,
        height: 3000,
        createdAt: DateTime(2026, 12, 19, 10, 0, 1),
        albumId: 'all',
      ),
      MediaItem(
        id: 'b2',
        sizeBytes: 5 * 1024 * 1024,
        width: 4000,
        height: 3000,
        createdAt: DateTime(2026, 12, 19, 10, 0, 2),
        albumId: 'all',
      ),
      MediaItem(
        id: 'b3',
        sizeBytes: 4 * 1024 * 1024,
        width: 4000,
        height: 3000,
        createdAt: DateTime(2026, 12, 19, 10, 0, 3),
        albumId: 'all',
      ),
    ];

    final gallery = FakeGalleryRepository(
      albums: const <MediaAlbum>[album],
      mediaByAlbum: <String, List<MediaItem>>{'all': items},
    );
    final store = FakeReviewStore();
    await store.upsertAnalysisBatch(<AnalysisResult>[
      AnalysisResult(
        mediaId: 'b1',
        modifiedAt: items[0].modifiedAtMs,
        dHash: 100,
        laplacianVar: 90,
        meanLuma: 128,
        stdLuma: 40,
        burstGroupId: 'burst_1',
        isBurstBest: false,
        cullScore: 80,
        primaryBadge: CullBadge.burstRunnerUp,
        tierCompleted: 2,
        analyzedAt: items[0].modifiedAtMs,
      ),
      AnalysisResult(
        mediaId: 'b2',
        modifiedAt: items[1].modifiedAtMs,
        dHash: 101,
        laplacianVar: 220,
        meanLuma: 128,
        stdLuma: 40,
        burstGroupId: 'burst_1',
        isBurstBest: true,
        cullScore: 15,
        primaryBadge: CullBadge.bestPick,
        tierCompleted: 2,
        analyzedAt: items[1].modifiedAtMs,
      ),
      AnalysisResult(
        mediaId: 'b3',
        modifiedAt: items[2].modifiedAtMs,
        dHash: 102,
        laplacianVar: 110,
        meanLuma: 128,
        stdLuma: 40,
        burstGroupId: 'burst_1',
        isBurstBest: false,
        cullScore: 78,
        primaryBadge: CullBadge.burstRunnerUp,
        tierCompleted: 2,
        analyzedAt: items[2].modifiedAtMs,
      ),
    ]);

    final container = ProviderContainer(
      overrides: [
        galleryRepositoryProvider.overrideWithValue(gallery),
        reviewStoreProvider.overrideWithValue(store),
        mlSignalProvider.overrideWithValue(FakeMlSignalProvider()),
        galleryIndexerProvider.overrideWithValue(
          createNoopIndexer(gallery: gallery, store: store),
        ),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(deckControllerProvider.notifier);
    await controller.initialize();
    controller.setMode(CleanupMode.burstShowdown);

    expect(container.read(deckControllerProvider).activeCluster?.groupId, 'burst_1');
    expect(container.read(deckControllerProvider).showdownWinnerIds, <String>{'b2'});

    // Switch winner from b2 to b3 (select b3, then deselect b2).
    controller.toggleShowdownWinner('b3');
    controller.toggleShowdownWinner('b2');
    expect(container.read(deckControllerProvider).showdownWinnerIds, <String>{'b3'});

    final result = await controller.commitShowdownCluster();
    expect(result.keptItems.map((e) => e.id).toList(), <String>['b3']);
    expect(result.stagedItems.map((e) => e.id).toSet(), <String>{'b1', 'b2'});
    expect(store.reviewed['b3'], ReviewStatus.kept);
    expect(container.read(deckControllerProvider).stagedCount, 2);
    expect(container.read(deckControllerProvider).activeCluster, isNull);
  });
}
