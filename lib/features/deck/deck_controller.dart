import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/media_item.dart';
import '../../data/models/review_status.dart';
import '../../data/models/session_summary.dart';
import '../../data/repositories/gallery_repository.dart';
import '../../data/repositories/review_database.dart';

final galleryRepositoryProvider = Provider<GalleryRepository>(
  (ref) => PhotoManagerGalleryRepository(),
);

final reviewStoreProvider = Provider<ReviewStore>(
  (ref) => ReviewDatabase(),
);

final thumbnailCacheProvider = Provider<ThumbnailCache>((ref) {
  final cache = ThumbnailCache(ref.watch(galleryRepositoryProvider));
  ref.onDispose(cache.clear);
  return cache;
});

final deckControllerProvider = NotifierProvider<DeckController, DeckState>(
  DeckController.new,
);

/// In-memory bounded LRU thumbnail cache with request deduplication.
class ThumbnailCache {
  ThumbnailCache(this._repository, {this.maxEntries = 60});

  final GalleryRepository _repository;
  final int maxEntries;

  final LinkedHashMap<String, Uint8List> _entries =
      LinkedHashMap<String, Uint8List>();
  final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};

  Uint8List? getCached(String mediaId) {
    final bytes = _entries.remove(mediaId);
    if (bytes != null) {
      _entries[mediaId] = bytes;
    }
    return bytes;
  }

  Future<Uint8List?> load(
    String mediaId, {
    int width = 900,
    int height = 1200,
  }) {
    final cached = getCached(mediaId);
    if (cached != null) {
      return SynchronousFuture<Uint8List?>(cached);
    }

    final existing = _inFlight[mediaId];
    if (existing != null) {
      return existing;
    }

    final future = _fetchAndCache(mediaId, width: width, height: height);
    _inFlight[mediaId] = future;
    return future;
  }

  Future<Uint8List?> _fetchAndCache(
    String mediaId, {
    required int width,
    required int height,
  }) async {
    try {
      final bytes = await _repository.getThumbnailBytes(
        mediaId,
        width: width,
        height: height,
      );
      if (bytes != null && bytes.isNotEmpty) {
        _entries.remove(mediaId);
        _entries[mediaId] = bytes;
        while (_entries.length > maxEntries) {
          _entries.remove(_entries.keys.first);
        }
      }
      return bytes;
    } catch (_) {
      return null;
    } finally {
      final _ = _inFlight.remove(mediaId);
    }
  }

  void preload(Iterable<String> mediaIds) {
    for (final id in mediaIds) {
      unawaited(load(id));
    }
  }

  void removeIds(Iterable<String> mediaIds) {
    for (final id in mediaIds) {
      _entries.remove(id);
    }
  }

  void clear() {
    _entries.clear();
    _inFlight.clear();
  }
}

enum SwipeActionType {
  trash,
  keep,
  skip,
}

@immutable
class SwipeHistoryEntry {
  const SwipeHistoryEntry({
    required this.item,
    required this.action,
  });

  final MediaItem item;
  final SwipeActionType action;
}

@immutable
class DeckState {
  const DeckState({
    this.permissionStatus = GalleryPermissionStatus.unknown,
    this.isInitializing = false,
    this.isLoadingAlbum = false,
    this.isLoadingMore = false,
    this.isCommittingTrash = false,
    this.hasMorePages = false,
    this.albums = const <MediaAlbum>[],
    this.selectedAlbum,
    this.deck = const <MediaItem>[],
    this.trashTray = const <MediaItem>[],
    this.undoStack = const <SwipeHistoryEntry>[],
    this.lifetimeStats = LifetimeStats.empty,
    this.errorMessage,
  });

  final GalleryPermissionStatus permissionStatus;
  final bool isInitializing;
  final bool isLoadingAlbum;
  final bool isLoadingMore;
  final bool isCommittingTrash;
  final bool hasMorePages;
  final List<MediaAlbum> albums;
  final MediaAlbum? selectedAlbum;
  final List<MediaItem> deck;
  final List<MediaItem> trashTray;
  final List<SwipeHistoryEntry> undoStack;
  final LifetimeStats lifetimeStats;
  final String? errorMessage;

  MediaItem? get currentCard => deck.isEmpty ? null : deck.first;

  int get stagedCount => trashTray.length;

  int get stagedBytes =>
      trashTray.fold<int>(0, (sum, item) => sum + item.sizeBytes);

  bool get canUndo => undoStack.isNotEmpty;

  DeckState copyWith({
    GalleryPermissionStatus? permissionStatus,
    bool? isInitializing,
    bool? isLoadingAlbum,
    bool? isLoadingMore,
    bool? isCommittingTrash,
    bool? hasMorePages,
    List<MediaAlbum>? albums,
    MediaAlbum? selectedAlbum,
    bool clearSelectedAlbum = false,
    List<MediaItem>? deck,
    List<MediaItem>? trashTray,
    List<SwipeHistoryEntry>? undoStack,
    LifetimeStats? lifetimeStats,
    String? errorMessage,
    bool clearError = false,
  }) {
    return DeckState(
      permissionStatus: permissionStatus ?? this.permissionStatus,
      isInitializing: isInitializing ?? this.isInitializing,
      isLoadingAlbum: isLoadingAlbum ?? this.isLoadingAlbum,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isCommittingTrash: isCommittingTrash ?? this.isCommittingTrash,
      hasMorePages: hasMorePages ?? this.hasMorePages,
      albums: albums ?? this.albums,
      selectedAlbum: clearSelectedAlbum
          ? null
          : (selectedAlbum ?? this.selectedAlbum),
      deck: deck ?? this.deck,
      trashTray: trashTray ?? this.trashTray,
      undoStack: undoStack ?? this.undoStack,
      lifetimeStats: lifetimeStats ?? this.lifetimeStats,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class DeckController extends Notifier<DeckState> {
  static const int _pageSize = 60;
  static const int _minInitialBuffer = 20;
  static const int _prefetchThreshold = 15;

  late GalleryRepository _gallery;
  late ReviewStore _store;

  int _nextPage = 0;
  int _loadGeneration = 0;
  Future<void> _dbChain = Future<void>.value();

  @override
  DeckState build() {
    _gallery = ref.watch(galleryRepositoryProvider);
    _store = ref.watch(reviewStoreProvider);
    return const DeckState();
  }

  Future<T> _enqueueDb<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _dbChain = _dbChain.then((_) async {
      try {
        final result = await action();
        if (!completer.isCompleted) {
          completer.complete(result);
        }
      } catch (error, stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      }
    });
    return completer.future;
  }

  /// Waits for queued SQLite writes to finish (useful before assertions/shutdown).
  Future<void> flushPendingWrites() => _dbChain;

  Future<void> initialize() async {
    state = state.copyWith(isInitializing: true, clearError: true);
    try {
      final results = await Future.wait<Object>(<Future<Object>>[
        _gallery.getPermissionStatus(),
        _store.getLifetimeStats(),
      ]);
      final permission = results[0] as GalleryPermissionStatus;
      final stats = results[1] as LifetimeStats;
      state = state.copyWith(
        permissionStatus: permission,
        lifetimeStats: stats,
        isInitializing: false,
      );
      if (permission.hasMediaAccess) {
        await loadAlbumsAndDeck();
      }
    } catch (_) {
      state = state.copyWith(
        isInitializing: false,
        errorMessage: 'Unable to initialize gallery access.',
      );
    }
  }

  Future<void> requestPermission() async {
    state = state.copyWith(isInitializing: true, clearError: true);
    try {
      final status = await _gallery.requestPermission();
      state = state.copyWith(
        permissionStatus: status,
        isInitializing: false,
      );
      if (status.hasMediaAccess) {
        await loadAlbumsAndDeck();
      }
    } catch (_) {
      state = state.copyWith(
        isInitializing: false,
        errorMessage: 'Could not request gallery permission.',
      );
    }
  }

  Future<void> refreshPermissionOnResume() async {
    try {
      final status = await _gallery.getPermissionStatus();
      final hadAccess = state.permissionStatus.hasMediaAccess;
      state = state.copyWith(permissionStatus: status);
      if (!hadAccess && status.hasMediaAccess) {
        await loadAlbumsAndDeck();
      }
    } catch (_) {
      // Keep current state when lifecycle resume check fails transiently.
    }
  }

  Future<void> openAppSettings() => _gallery.openAppSettings();

  Future<void> manageLimitedPhotos() async {
    await _gallery.presentLimitedPicker();
    await loadAlbumsAndDeck(preserveSelection: true);
  }

  Future<void> loadAlbumsAndDeck({bool preserveSelection = false}) async {
    state = state.copyWith(isLoadingAlbum: true, clearError: true);
    try {
      final albums = await _gallery.getAlbums();
      if (albums.isEmpty) {
        state = state.copyWith(
          albums: const <MediaAlbum>[],
          clearSelectedAlbum: true,
          deck: const <MediaItem>[],
          hasMorePages: false,
          isLoadingAlbum: false,
        );
        return;
      }

      MediaAlbum target = albums.firstWhere(
        (album) => album.isAll,
        orElse: () => albums.first,
      );
      if (preserveSelection && state.selectedAlbum != null) {
        final existingId = state.selectedAlbum!.id;
        for (final album in albums) {
          if (album.id == existingId) {
            target = album;
            break;
          }
        }
      }

      state = state.copyWith(albums: albums);
      await selectAlbum(target);
    } catch (_) {
      state = state.copyWith(
        isLoadingAlbum: false,
        errorMessage: 'Failed to load device albums.',
      );
    }
  }

  Future<void> selectAlbum(MediaAlbum album) async {
    final generation = ++_loadGeneration;
    _nextPage = 0;

    state = state.copyWith(
      selectedAlbum: album,
      deck: const <MediaItem>[],
      undoStack: const <SwipeHistoryEntry>[],
      hasMorePages: true,
      isLoadingAlbum: true,
      isLoadingMore: false,
      clearError: true,
    );

    try {
      final excludedIds = await _loadExcludedIds();
      final loaded = <MediaItem>[];
      var hasMore = true;

      while (hasMore && loaded.length < _minInitialBuffer) {
        final pageItems = await _gallery.getMediaInAlbum(
          album.id,
          page: _nextPage,
          pageSize: _pageSize,
        );
        if (generation != _loadGeneration) {
          return;
        }
        _nextPage += 1;
        hasMore = pageItems.length >= _pageSize;

        for (final item in pageItems) {
          if (!excludedIds.contains(item.id)) {
            excludedIds.add(item.id);
            loaded.add(item);
          }
        }
      }

      if (generation != _loadGeneration) {
        return;
      }

      state = state.copyWith(
        deck: loaded,
        hasMorePages: hasMore,
        isLoadingAlbum: false,
      );
    } catch (_) {
      if (generation != _loadGeneration) {
        return;
      }
      state = state.copyWith(
        isLoadingAlbum: false,
        hasMorePages: false,
        errorMessage: 'Failed to load photos from ${album.displayName}.',
      );
    }
  }

  Future<Set<String>> _loadExcludedIds() async {
    final reviewed = await _store.getReviewedMediaIds();
    final staged = state.trashTray.map((item) => item.id);
    return <String>{...reviewed, ...staged};
  }

  Future<void> loadMoreIfNeeded() async {
    final album = state.selectedAlbum;
    if (album == null ||
        state.isLoadingAlbum ||
        state.isLoadingMore ||
        !state.hasMorePages ||
        state.deck.length > _prefetchThreshold) {
      return;
    }

    final generation = _loadGeneration;
    state = state.copyWith(isLoadingMore: true);

    try {
      final excludedIds = await _loadExcludedIds();
      for (final item in state.deck) {
        excludedIds.add(item.id);
      }

      final appended = <MediaItem>[];
      var hasMore = state.hasMorePages;

      while (hasMore && appended.isEmpty) {
        final pageItems = await _gallery.getMediaInAlbum(
          album.id,
          page: _nextPage,
          pageSize: _pageSize,
        );
        if (generation != _loadGeneration) {
          return;
        }
        _nextPage += 1;
        hasMore = pageItems.length >= _pageSize;

        for (final item in pageItems) {
          if (!excludedIds.contains(item.id)) {
            excludedIds.add(item.id);
            appended.add(item);
          }
        }
      }

      if (generation != _loadGeneration) {
        return;
      }

      state = state.copyWith(
        deck: <MediaItem>[...state.deck, ...appended],
        hasMorePages: hasMore,
        isLoadingMore: false,
      );
    } catch (_) {
      if (generation != _loadGeneration) {
        return;
      }
      state = state.copyWith(isLoadingMore: false);
    }
  }

  /// Stages the top photo in the Trash Tray without touching Android MediaStore.
  MediaItem? swipeLeft() {
    if (state.deck.isEmpty) {
      return null;
    }
    final item = state.deck.first;
    final nextDeck = state.deck.sublist(1);
    final nextTray = _sortedNewestFirst(
      <MediaItem>[
        ...state.trashTray.where((existing) => existing.id != item.id),
        item,
      ],
    );
    final nextUndo = <SwipeHistoryEntry>[
      ...state.undoStack,
      SwipeHistoryEntry(item: item, action: SwipeActionType.trash),
    ];

    state = state.copyWith(
      deck: nextDeck,
      trashTray: nextTray,
      undoStack: nextUndo,
    );
    unawaited(loadMoreIfNeeded());
    return item;
  }

  /// Marks the top photo as kept in SQLite and advances the deck.
  Future<MediaItem?> swipeRight() async {
    if (state.deck.isEmpty) {
      return null;
    }
    final item = state.deck.first;
    final nextDeck = state.deck.sublist(1);
    final nextUndo = <SwipeHistoryEntry>[
      ...state.undoStack,
      SwipeHistoryEntry(item: item, action: SwipeActionType.keep),
    ];

    state = state.copyWith(
      deck: nextDeck,
      undoStack: nextUndo,
    );

    await _enqueueDb(
      () => _store.markMedia(item.id, ReviewStatus.kept, item.sizeBytes),
    );
    unawaited(loadMoreIfNeeded());
    return item;
  }

  /// Moves the top photo to the end of the current session without writing to SQLite.
  MediaItem? swipeUp() {
    if (state.deck.isEmpty) {
      return null;
    }
    final item = state.deck.first;
    final nextDeck = <MediaItem>[...state.deck.sublist(1), item];
    final nextUndo = <SwipeHistoryEntry>[
      ...state.undoStack,
      SwipeHistoryEntry(item: item, action: SwipeActionType.skip),
    ];

    state = state.copyWith(
      deck: nextDeck,
      undoStack: nextUndo,
    );
    return item;
  }

  /// Reverts the last swipe action (supports multi-step undo across trash, keep, skip).
  Future<SwipeHistoryEntry?> undo() async {
    if (state.undoStack.isEmpty) {
      return null;
    }
    final entry = state.undoStack.last;
    final nextUndo = state.undoStack.sublist(0, state.undoStack.length - 1);
    final filteredDeck = state.deck
        .where((existing) => existing.id != entry.item.id)
        .toList();
    final nextDeck = <MediaItem>[entry.item, ...filteredDeck];

    switch (entry.action) {
      case SwipeActionType.trash:
        final nextTray = state.trashTray
            .where((existing) => existing.id != entry.item.id)
            .toList();
        state = state.copyWith(
          deck: nextDeck,
          trashTray: nextTray,
          undoStack: nextUndo,
        );
      case SwipeActionType.keep:
        state = state.copyWith(
          deck: nextDeck,
          undoStack: nextUndo,
        );
        await _enqueueDb(() => _store.deleteReviewedMedia(entry.item.id));
      case SwipeActionType.skip:
        state = state.copyWith(
          deck: nextDeck,
          undoStack: nextUndo,
        );
    }

    return entry;
  }

  /// Rescues a staged item from the Trash Tray and puts it back on top of the deck.
  void rescueFromTray(MediaItem item) {
    final existsInTray = state.trashTray.any((entry) => entry.id == item.id);
    if (!existsInTray) {
      return;
    }

    final nextTray = state.trashTray
        .where((entry) => entry.id != item.id)
        .toList();
    final filteredDeck = state.deck
        .where((entry) => entry.id != item.id)
        .toList();
    final nextDeck = <MediaItem>[item, ...filteredDeck];
    final nextUndo = state.undoStack
        .where(
          (entry) =>
              !(entry.action == SwipeActionType.trash &&
                  entry.item.id == item.id),
        )
        .toList();

    state = state.copyWith(
      trashTray: nextTray,
      deck: nextDeck,
      undoStack: nextUndo,
    );
  }

  /// Sends all staged items to Android's 30-day Recycle Bin in ONE native batch call.
  /// If cancelled, denied, unsupported, or failed, preserves every un-trashed item.
  Future<TrashCommitResult> commitTrash() async {
    if (state.isCommittingTrash || state.trashTray.isEmpty) {
      return TrashCommitResult(
        trashedIds: const <String>[],
        remainingCount: state.trashTray.length,
      );
    }

    final itemsToTrash = List<MediaItem>.of(state.trashTray);
    state = state.copyWith(isCommittingTrash: true, clearError: true);

    List<String> trashedIds;
    try {
      trashedIds = await _gallery.moveToTrash(itemsToTrash);
    } on TrashUnsupportedException catch (error) {
      state = state.copyWith(
        isCommittingTrash: false,
        errorMessage: error.message,
      );
      return TrashCommitResult(
        trashedIds: const <String>[],
        remainingCount: itemsToTrash.length,
        unsupported: true,
        errorMessage: error.message,
      );
    } catch (_) {
      const message =
          'Could not move photos to Recycle Bin. Your Trash Tray is still safe.';
      state = state.copyWith(
        isCommittingTrash: false,
        errorMessage: message,
      );
      return TrashCommitResult(
        trashedIds: const <String>[],
        remainingCount: itemsToTrash.length,
        errorMessage: message,
      );
    }

    if (trashedIds.isEmpty) {
      state = state.copyWith(isCommittingTrash: false);
      return TrashCommitResult(
        trashedIds: const <String>[],
        remainingCount: itemsToTrash.length,
        cancelled: true,
      );
    }

    final trashedIdSet = trashedIds.toSet();
    final trashedItems = itemsToTrash
        .where((item) => trashedIdSet.contains(item.id))
        .toList();
    if (trashedItems.isEmpty) {
      state = state.copyWith(isCommittingTrash: false);
      return TrashCommitResult(
        trashedIds: const <String>[],
        remainingCount: itemsToTrash.length,
        cancelled: true,
      );
    }

    final confirmedIds = trashedItems.map((item) => item.id).toList();
    final confirmedIdSet = confirmedIds.toSet();
    final remainingItems = state.trashTray
        .where((item) => !confirmedIdSet.contains(item.id))
        .toList();
    final freedBytes = trashedItems.fold<int>(
      0,
      (sum, item) => sum + item.sizeBytes,
    );

    final updatedStats = await _enqueueDb<LifetimeStats>(() async {
      await _store.markMediaBatch(trashedItems, ReviewStatus.trashed);
      await _store.recordCleanup(
        deletedCount: trashedItems.length,
        freedBytes: freedBytes,
      );
      return _store.getLifetimeStats();
    });

    final nextUndo = state.undoStack
        .where((entry) => !confirmedIdSet.contains(entry.item.id))
        .toList();

    final summary = SessionSummary(
      clearedCount: trashedItems.length,
      freedBytes: freedBytes,
      lifetimeStats: updatedStats,
      remainingInTray: remainingItems.length,
    );

    final decrementedAlbums = state.albums.map((album) {
      final matching = trashedItems.where(
        (item) => album.isAll || item.albumId == album.id,
      ).length;
      if (matching == 0) {
        return album;
      }
      final nextCount = album.assetCount - matching;
      return MediaAlbum(
        id: album.id,
        name: album.name,
        assetCount: nextCount < 0 ? 0 : nextCount,
        isAll: album.isAll,
      );
    }).toList();

    MediaAlbum? nextSelected = state.selectedAlbum;
    if (nextSelected != null) {
      for (final album in decrementedAlbums) {
        if (album.id == nextSelected!.id) {
          nextSelected = album;
          break;
        }
      }
    }

    state = state.copyWith(
      trashTray: remainingItems,
      undoStack: nextUndo,
      lifetimeStats: updatedStats,
      albums: decrementedAlbums,
      selectedAlbum: nextSelected,
      isCommittingTrash: false,
    );

    return TrashCommitResult(
      trashedIds: confirmedIds,
      remainingCount: remainingItems.length,
      summary: summary,
    );
  }

  Future<void> resetReviewedHistory() async {
    await _enqueueDb(_store.resetReviewedHistory);
    final album = state.selectedAlbum;
    if (album != null) {
      await selectAlbum(album);
    } else {
      state = state.copyWith(undoStack: const <SwipeHistoryEntry>[]);
    }
  }

  static List<MediaItem> _sortedNewestFirst(List<MediaItem> items) {
    final copy = List<MediaItem>.of(items);
    copy.sort((a, b) {
      final dateCompare = b.createdAt.compareTo(a.createdAt);
      if (dateCompare != 0) {
        return dateCompare;
      }
      return b.id.compareTo(a.id);
    });
    return copy;
  }
}
