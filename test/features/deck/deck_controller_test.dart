import 'package:cull/data/models/media_item.dart';
import 'package:cull/data/models/review_status.dart';
import 'package:cull/data/repositories/gallery_repository.dart';
import 'package:cull/features/deck/deck_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';

void main() {
  late FakeGalleryRepository gallery;
  late FakeReviewStore store;
  late ProviderContainer container;
  late List<MediaItem> sampleItems;

  const allAlbum = MediaAlbum(
    id: 'all',
    name: 'Recent',
    assetCount: 4,
    isAll: true,
  );

  setUp(() async {
    sampleItems = <MediaItem>[
      MediaItem(
        id: 'p1',
        sizeBytes: 4 * 1024 * 1024,
        width: 4000,
        height: 3000,
        createdAt: DateTime(2026, 12, 15),
        albumId: 'all',
      ),
      MediaItem(
        id: 'p2',
        sizeBytes: 6 * 1024 * 1024,
        width: 3024,
        height: 4032,
        createdAt: DateTime(2026, 12, 14),
        albumId: 'all',
      ),
      MediaItem(
        id: 'p3',
        sizeBytes: 10 * 1024 * 1024,
        width: 1920,
        height: 1080,
        createdAt: DateTime(2026, 12, 12),
        albumId: 'all',
      ),
      MediaItem(
        id: 'p4',
        sizeBytes: 2 * 1024 * 1024,
        width: 1080,
        height: 2400,
        createdAt: DateTime(2026, 12, 10),
        albumId: 'all',
      ),
    ];

    gallery = FakeGalleryRepository(
      albums: const <MediaAlbum>[allAlbum],
      mediaByAlbum: <String, List<MediaItem>>{'all': sampleItems},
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
  });

  tearDown(() {
    container.dispose();
  });

  DeckController controller() =>
      container.read(deckControllerProvider.notifier);
  DeckState readState() => container.read(deckControllerProvider);

  test('swiping left stages item and increments staged bytes without deleting', () {
    final staged = controller().swipeLeft();
    expect(staged?.id, 'p1');
    expect(readState().deck.map((item) => item.id).toList(), <String>['p2', 'p3', 'p4']);
    expect(readState().stagedCount, 1);
    expect(readState().stagedBytes, 4 * 1024 * 1024);
    expect(gallery.moveToTrashCallCount, 0);
    expect(store.reviewed, isEmpty);

    controller().swipeLeft();
    expect(readState().stagedCount, 2);
    expect(readState().stagedBytes, 10 * 1024 * 1024);
    // Trash tray stays sorted newest-first.
    expect(readState().trashTray.map((item) => item.id).toList(), <String>['p1', 'p2']);
  });

  test('swiping right persists kept status and removes item from deck', () async {
    final kept = await controller().swipeRight();
    expect(kept?.id, 'p1');
    expect(readState().deck.map((item) => item.id).toList(), <String>['p2', 'p3', 'p4']);
    expect(store.reviewed['p1'], ReviewStatus.kept);
    expect(readState().stagedCount, 0);
  });

  test('swiping up moves item to end of session without writing to DB', () {
    final skipped = controller().swipeUp();
    expect(skipped?.id, 'p1');
    expect(
      readState().deck.map((item) => item.id).toList(),
      <String>['p2', 'p3', 'p4', 'p1'],
    );
    expect(store.reviewed, isEmpty);
    expect(readState().stagedCount, 0);
  });

  test('multi-step undo restores trashed, kept, and skipped items accurately', () async {
    controller().swipeLeft(); // p1 -> trash
    await controller().swipeRight(); // p2 -> keep (persisted)
    controller().swipeUp(); // p3 -> skip (moved to tail)

    expect(readState().currentCard?.id, 'p4');
    expect(readState().stagedBytes, 4 * 1024 * 1024);
    expect(store.reviewed['p2'], ReviewStatus.kept);

    // Undo skip (p3 returns to top).
    final undoSkip = await controller().undo();
    expect(undoSkip?.action, SwipeActionType.skip);
    expect(readState().currentCard?.id, 'p3');
    expect(
      readState().deck.map((item) => item.id).toList(),
      <String>['p3', 'p4'],
    );

    // Undo keep (p2 returns to top and DB entry is removed).
    final undoKeep = await controller().undo();
    expect(undoKeep?.action, SwipeActionType.keep);
    expect(readState().currentCard?.id, 'p2');
    expect(store.reviewed.containsKey('p2'), isFalse);

    // Undo trash (p1 returns to top and staged bytes drop to 0).
    final undoTrash = await controller().undo();
    expect(undoTrash?.action, SwipeActionType.trash);
    expect(readState().currentCard?.id, 'p1');
    expect(readState().stagedCount, 0);
    expect(readState().stagedBytes, 0);
    expect(readState().canUndo, isFalse);
  });

  test('rescuing an item from Trash Tray restores it to top of deck', () {
    controller().swipeLeft(); // p1 -> trash
    controller().swipeLeft(); // p2 -> trash
    expect(readState().currentCard?.id, 'p3');
    expect(readState().stagedCount, 2);

    controller().rescueFromTray(sampleItems[0]); // rescue p1
    expect(readState().currentCard?.id, 'p1');
    expect(readState().trashTray.map((item) => item.id).toList(), <String>['p2']);
    expect(readState().stagedBytes, 6 * 1024 * 1024);
  });

  test('batch commit cancellation preserves all staged items in tray', () async {
    controller().swipeLeft(); // p1
    controller().swipeLeft(); // p2
    gallery.onMoveToTrash = (_) async => const <String>[];

    final result = await controller().commitTrash();
    expect(result.cancelled, isTrue);
    expect(result.didTrashAny, isFalse);
    expect(readState().stagedCount, 2);
    expect(readState().stagedBytes, 10 * 1024 * 1024);
    expect(store.cleanupHistory, isEmpty);
    expect(store.reviewed, isEmpty);
  });

  test('batch commit failure and unsupported API preserve staged items', () async {
    controller().swipeLeft(); // p1
    gallery.onMoveToTrash = (_) async => throw Exception('boom');

    final failResult = await controller().commitTrash();
    expect(failResult.errorMessage, isNotNull);
    expect(readState().stagedCount, 1);
    expect(store.cleanupHistory, isEmpty);

    gallery.onMoveToTrash = (_) async =>
        throw const TrashUnsupportedException('Android 11+ required');

    final unsupportedResult = await controller().commitTrash();
    expect(unsupportedResult.unsupported, isTrue);
    expect(readState().stagedCount, 1);
    expect(store.cleanupHistory, isEmpty);
  });

  test('batch commit partial success only clears confirmed IDs', () async {
    controller().swipeLeft(); // p1 (4 MB)
    controller().swipeLeft(); // p2 (6 MB)
    gallery.onMoveToTrash = (_) async => const <String>['p1'];

    final result = await controller().commitTrash();
    expect(result.hasPartialRemainder, isTrue);
    expect(result.trashedIds, <String>['p1']);
    expect(readState().trashTray.map((item) => item.id).toList(), <String>['p2']);
    expect(readState().stagedBytes, 6 * 1024 * 1024);
    expect(store.reviewed['p1'], ReviewStatus.trashed);
    expect(store.reviewed.containsKey('p2'), isFalse);
    expect(store.cleanupHistory.length, 1);
    expect(store.cleanupHistory.first.deletedCount, 1);
    expect(store.cleanupHistory.first.freedBytes, 4 * 1024 * 1024);
  });

  test('batch commit success clears tray, logs cleanup history, and updates stats', () async {
    controller().swipeLeft(); // p1 (4 MB)
    controller().swipeLeft(); // p2 (6 MB)

    final result = await controller().commitTrash();
    expect(gallery.moveToTrashCallCount, 1);
    expect(result.didTrashAny, isTrue);
    expect(result.remainingCount, 0);
    expect(result.summary?.clearedCount, 2);
    expect(result.summary?.freedBytes, 10 * 1024 * 1024);
    expect(readState().trashTray, isEmpty);
    expect(readState().stagedBytes, 0);
    expect(store.reviewed['p1'], ReviewStatus.trashed);
    expect(store.reviewed['p2'], ReviewStatus.trashed);
    expect(store.cleanupHistory.length, 1);
    expect(readState().lifetimeStats.totalCleared, 2);
    expect(readState().lifetimeStats.totalFreedBytes, 10 * 1024 * 1024);
  });

  test('already kept items are filtered out and restored on resetReviewedHistory', () async {
    await store.markMedia('p1', ReviewStatus.kept, sampleItems[0].sizeBytes);
    await controller().selectAlbum(allAlbum);
    expect(readState().deck.map((item) => item.id).toList(), <String>['p2', 'p3', 'p4']);

    await controller().resetReviewedHistory();
    expect(
      readState().deck.map((item) => item.id).toList(),
      <String>['p1', 'p2', 'p3', 'p4'],
    );
  });
}
