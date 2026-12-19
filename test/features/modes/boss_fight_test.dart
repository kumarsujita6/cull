import 'package:cull/data/models/media_item.dart';
import 'package:cull/features/deck/deck_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';

void main() {
  const album = MediaAlbum(id: 'all', name: 'Videos', assetCount: 2, isAll: true);
  const mb = 1024 * 1024;

  test('Boss Fight calculates HP target, deals damage on stage, restores on undo, and hits victory at 0 HP', () async {
    final items = <MediaItem>[
      MediaItem(
        id: 'v1',
        sizeBytes: 120 * mb,
        width: 3840,
        height: 2160,
        createdAt: DateTime(2026, 12, 19),
        albumId: 'all',
        isVideo: true,
        durationSeconds: 45,
      ),
      MediaItem(
        id: 'v2',
        sizeBytes: 80 * mb,
        width: 1920,
        height: 1080,
        createdAt: DateTime(2026, 12, 18),
        albumId: 'all',
        isVideo: true,
        durationSeconds: 30,
      ),
    ];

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
    controller.setMode(CleanupMode.bossFight);

    final initial = container.read(deckControllerProvider);
    expect(initial.bossTargetBytes, 200 * mb);
    expect(initial.bossCurrentHpBytes, 200 * mb);
    expect(initial.isBossDefeated, isFalse);

    // Stage v1 (120 MB damage).
    controller.stageItem(items[0], fromBossFight: true);
    expect(container.read(deckControllerProvider).bossCurrentHpBytes, 80 * mb);
    expect(container.read(deckControllerProvider).bossHpFraction, closeTo(0.4, 0.001));

    // Undo restores Boss HP back to 200 MB.
    await controller.undo();
    expect(container.read(deckControllerProvider).bossCurrentHpBytes, 200 * mb);

    // Stage both heavy videos -> Boss defeated at 0 HP.
    controller.stageItem(items[0], fromBossFight: true);
    controller.stageItem(items[1], fromBossFight: true);
    expect(container.read(deckControllerProvider).bossCurrentHpBytes, 0);
    expect(container.read(deckControllerProvider).isBossDefeated, isTrue);
  });
}
