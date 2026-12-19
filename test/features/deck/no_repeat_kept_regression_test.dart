import 'dart:async';

import 'package:cull/data/models/media_item.dart';
import 'package:cull/data/models/review_status.dart';
import 'package:cull/features/deck/deck_controller.dart';
import 'package:cull/intelligence/models/analysis_result.dart';
import 'package:cull/intelligence/models/cull_badge.dart';
import 'package:cull/intelligence/models/tier1_metrics.dart';
import 'package:cull/intelligence/models/tier2_signals.dart';
import 'package:cull/intelligence/workers/gallery_indexer.dart';
import 'package:cull/intelligence/workers/tier1_isolate_worker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';

void main() {
  const album = MediaAlbum(
    id: 'all',
    name: 'Camera',
    assetCount: 4,
    isAll: true,
  );

  List<MediaItem> buildItems({bool includeDuplicateId = false}) {
    final base = <MediaItem>[
      MediaItem(
        id: 'p1',
        sizeBytes: 3 * 1024 * 1024,
        width: 4000,
        height: 3000,
        createdAt: DateTime(2026, 12, 19),
        albumId: 'all',
        albumName: 'Camera',
      ),
      MediaItem(
        id: 'p2',
        sizeBytes: 3 * 1024 * 1024,
        width: 4000,
        height: 3000,
        createdAt: DateTime(2026, 12, 18),
        albumId: 'all',
        albumName: 'Camera',
      ),
      MediaItem(
        id: 'p3',
        sizeBytes: 3 * 1024 * 1024,
        width: 4000,
        height: 3000,
        createdAt: DateTime(2026, 12, 17),
        albumId: 'all',
        albumName: 'Camera',
      ),
    ];
    if (includeDuplicateId) {
      base.insert(1, base.first); // Repository emits duplicate media.id 'p1'.
    }
    return base;
  }

  test('keeping a photo during Tier 1 background indexing never resurrects it', () async {
    final items = buildItems();
    final gallery = FakeGalleryRepository(
      albums: const <MediaAlbum>[album],
      mediaByAlbum: <String, List<MediaItem>>{'all': items},
    );
    final store = FakeReviewStore();
    final gate = Completer<void>();

    final indexer = GalleryIndexer(
      gallery: gallery,
      store: store,
      yieldDelay: Duration.zero,
      tier1Runner: (batch) async {
        await gate.future;
        return batch
            .map(
              (work) => Tier1WorkOutput(
                mediaId: work.mediaId,
                metrics: const Tier1Metrics(
                  dHash: 42,
                  laplacianVar: 20,
                  meanLuma: 120,
                  stdLuma: 40,
                  isScreenshot: false,
                  isHeavyHitter: false,
                ),
              ),
            )
            .toList();
      },
    );

    final container = ProviderContainer(
      overrides: [
        galleryRepositoryProvider.overrideWithValue(gallery),
        reviewStoreProvider.overrideWithValue(store),
        mlSignalProvider.overrideWithValue(FakeMlSignalProvider()),
        galleryIndexerProvider.overrideWithValue(indexer),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(deckControllerProvider.notifier);
    await controller.initialize();

    // User keeps p1 BEFORE the in-flight Tier 1 isolate completes.
    await controller.keepItem(items[0]);
    expect(store.reviewed['p1'], ReviewStatus.kept);
    expect(container.read(deckControllerProvider).deck.map((e) => e.id), <String>['p2', 'p3']);

    // Now release Tier 1 batch containing stale p1 analysis.
    gate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await controller.flushPendingWrites();

    final deckIds = container.read(deckControllerProvider).deck.map((e) => e.id).toList();
    expect(deckIds, isNot(contains('p1')));
    expect(deckIds, <String>['p2', 'p3']);
  });

  test('keeping a photo during Tier 2 lookahead completion never resurrects it', () async {
    final items = buildItems();
    final gallery = FakeGalleryRepository(
      albums: const <MediaAlbum>[album],
      mediaByAlbum: <String, List<MediaItem>>{'all': items},
    );
    final store = FakeReviewStore();
    await store.upsertAnalysisBatch(<AnalysisResult>[
      for (final item in items)
        AnalysisResult(
          mediaId: item.id,
          modifiedAt: item.modifiedAtMs,
          dHash: item.id.hashCode,
          laplacianVar: 160,
          meanLuma: 128,
          stdLuma: 40,
          cullScore: 50,
          primaryBadge: CullBadge.none,
          tierCompleted: 1,
          analyzedAt: item.modifiedAtMs,
        ),
    ]);

    final gate = Completer<void>();
    final slowMl = _GatedMlProvider(gate);

    final container = ProviderContainer(
      overrides: [
        galleryRepositoryProvider.overrideWithValue(gallery),
        reviewStoreProvider.overrideWithValue(store),
        mlSignalProvider.overrideWithValue(slowMl),
        galleryIndexerProvider.overrideWithValue(
          createNoopIndexer(gallery: gallery, store: store),
        ),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(deckControllerProvider.notifier);
    await controller.initialize();

    // User keeps p1 while Tier 2 ML Kit is still running on p1.
    await controller.keepItem(items[0]);
    gate.complete();
    await controller.enrichUpcomingTier2();
    await controller.flushPendingWrites();

    final deckIds = container.read(deckControllerProvider).deck.map((e) => e.id).toList();
    expect(deckIds, isNot(contains('p1')));
  });

  test('toggling sort mode or reloading album never brings back kept photos', () async {
    final items = buildItems();
    final gallery = FakeGalleryRepository(
      albums: const <MediaAlbum>[album],
      mediaByAlbum: <String, List<MediaItem>>{'all': items},
    );
    final store = FakeReviewStore();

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
    await controller.keepItem(items[0]);

    controller.toggleSortMode();
    expect(container.read(deckControllerProvider).deck.map((e) => e.id), isNot(contains('p1')));

    controller.toggleSortMode();
    expect(container.read(deckControllerProvider).deck.map((e) => e.id), isNot(contains('p1')));

    await controller.selectAlbum(album);
    expect(container.read(deckControllerProvider).deck.map((e) => e.id), isNot(contains('p1')));
  });

  test('duplicate media.id entries from repository are deduplicated cleanly', () async {
    final items = buildItems(includeDuplicateId: true);
    final gallery = FakeGalleryRepository(
      albums: const <MediaAlbum>[album],
      mediaByAlbum: <String, List<MediaItem>>{'all': items},
    );
    final store = FakeReviewStore();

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

    await container.read(deckControllerProvider.notifier).initialize();
    final deckIds = container.read(deckControllerProvider).deck.map((e) => e.id).toList();
    expect(deckIds, <String>['p1', 'p2', 'p3']);
  });
}

class _GatedMlProvider extends FakeMlSignalProvider {
  _GatedMlProvider(this._gate);

  final Completer<void> _gate;

  @override
  Future<Tier2Signals> analyze(
    MediaItem item, {
    required double stdLuma,
  }) async {
    await _gate.future;
    return const Tier2Signals(
      faceCount: 1,
      eyesOpenProb: 0.9,
      smileProb: 0.8,
    );
  }
}
