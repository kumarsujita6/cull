import 'package:cull/data/models/media_item.dart';
import 'package:cull/data/models/review_status.dart';
import 'package:cull/features/deck/deck_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';

void main() {
  const album = MediaAlbum(id: 'all', name: 'Camera', assetCount: 6, isAll: true);

  late List<MediaItem> items;
  late FakeGalleryRepository gallery;
  late FakeReviewStore store;
  late ProviderContainer container;

  setUp(() async {
    items = List<MediaItem>.generate(
      6,
      (i) => MediaItem(
        id: 'p${i + 1}',
        sizeBytes: (i + 1) * 1024 * 1024,
        width: 3000,
        height: 4000,
        createdAt: DateTime(2026, 12, 20 - i),
        albumId: 'all',
      ),
    );
    gallery = FakeGalleryRepository(
      albums: const <MediaAlbum>[album],
      mediaByAlbum: <String, List<MediaItem>>{'all': items},
    );
    store = FakeReviewStore();
    container = ProviderContainer(
      overrides: [
        galleryRepositoryProvider.overrideWithValue(gallery),
        reviewStoreProvider.overrideWithValue(store),
        mlSignalProvider.overrideWithValue(FakeMlSignalProvider()),
        galleryIndexerProvider.overrideWithValue(
          createNoopIndexer(gallery: gallery, store: store),
        ),
      ],
    );
    await container.read(deckControllerProvider.notifier).initialize();
    container.read(deckControllerProvider.notifier).setMode(CleanupMode.popGrid);
  });

  tearDown(() => container.dispose());

  DeckController controller() => container.read(deckControllerProvider.notifier);
  DeckState readState() => container.read(deckControllerProvider);

  test('popping a subset stages popped photos and vaults the rest', () async {
    expect(readState().popGridBoard.map((e) => e.id).toList(), <String>['p1', 'p2', 'p3', 'p4']);

    controller().togglePopSelection('p1');
    controller().togglePopSelection('p3');
    final result = await controller().commitPopGridBoard();

    expect(result.stagedItems.map((e) => e.id).toList(), <String>['p1', 'p3']);
    expect(result.keptItems.map((e) => e.id).toList(), <String>['p2', 'p4']);
    expect(readState().stagedCount, 2);
    expect(store.reviewed['p2'], ReviewStatus.kept);
    expect(store.reviewed['p4'], ReviewStatus.kept);
    expect(readState().deck.map((e) => e.id).toList(), <String>['p5', 'p6']);
    expect(gallery.moveToTrashCallCount, 0);

    // Undo restores last staged item cleanly.
    await controller().undo();
    expect(readState().stagedCount, 1);
    expect(readState().currentCard?.id, 'p1');
  });

  test('popping 0 items vaults all 4 and advances to remaining deck', () async {
    final result = await controller().commitPopGridBoard();
    expect(result.stagedItems, isEmpty);
    expect(result.keptItems.length, 4);
    expect(readState().stagedCount, 0);
    expect(readState().deck.map((e) => e.id).toList(), <String>['p5', 'p6']);
    for (final id in const <String>['p1', 'p2', 'p3', 'p4']) {
      expect(store.reviewed[id], ReviewStatus.kept);
    }
  });
}
