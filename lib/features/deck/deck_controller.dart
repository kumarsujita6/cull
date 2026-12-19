import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/cache/tiered_image_cache.dart';
import '../../core/utils/byte_formatter.dart';
import '../../data/models/image_tier.dart';
import '../../data/models/media_item.dart';
import '../../data/models/review_status.dart';
import '../../data/models/session_summary.dart';
import '../../data/repositories/gallery_repository.dart';
import '../../data/repositories/review_database.dart';
import '../../intelligence/math/adaptive_learner.dart';
import '../../intelligence/math/burst_clusterer.dart';
import '../../intelligence/math/semantic_clusterer.dart';
import '../../intelligence/models/analysis_result.dart';
import '../../intelligence/models/preference_weight.dart';
import '../../intelligence/models/tier2_signals.dart';
import '../../intelligence/workers/embedding_provider.dart';
import '../../intelligence/workers/gallery_indexer.dart';
import '../../intelligence/workers/ml_signal_provider.dart';

final tieredImageCacheProvider = Provider<TieredImageCache>((ref) {
  final cache = TieredImageCache();
  ref.onDispose(cache.clear);
  return cache;
});

final galleryRepositoryProvider = Provider<GalleryRepository>(
  (ref) => PhotoManagerGalleryRepository(
    imageCache: ref.watch(tieredImageCacheProvider),
  ),
);

final reviewStoreProvider = Provider<ReviewStore>(
  (ref) => ReviewDatabase(),
);

final mlSignalProvider = Provider<MlSignalProvider>((ref) {
  final provider = MlKitSignalProvider(ref.watch(galleryRepositoryProvider));
  ref.onDispose(() {
    unawaited(provider.dispose());
  });
  return provider;
});

final embeddingProvider = Provider<EmbeddingProvider>((ref) {
  final provider = TfliteEmbeddingProvider();
  ref.onDispose(() {
    unawaited(provider.dispose());
  });
  return provider;
});

final galleryIndexerProvider = Provider<GalleryIndexer>((ref) {
  final indexer = GalleryIndexer(
    gallery: ref.watch(galleryRepositoryProvider),
    store: ref.watch(reviewStoreProvider),
    embeddingProvider: ref.watch(embeddingProvider),
  );
  ref.onDispose(indexer.cancel);
  return indexer;
});

final thumbnailCacheProvider = Provider<ThumbnailCache>((ref) {
  final cache = ThumbnailCache(
    ref.watch(galleryRepositoryProvider),
    tieredCache: ref.watch(tieredImageCacheProvider),
  );
  ref.onDispose(cache.clear);
  return cache;
});

final deckControllerProvider = NotifierProvider<DeckController, DeckState>(
  DeckController.new,
);

enum CleanupMode {
  autoPilot('Auto-Pilot'),
  lightTable('Light Table'),
  popGrid('Pop Grid'),
  burstShowdown('Showdown'),
  bossFight('Boss Fight');

  const CleanupMode(this.label);

  final String label;
}

enum DeckSortMode {
  smartPurge,
  newestFirst,
}

@immutable
class MediaCluster {
  const MediaCluster({
    required this.groupId,
    required this.isDuplicateGroup,
    required this.items,
    required this.recommendedWinnerIds,
  });

  final String groupId;
  final bool isDuplicateGroup;
  final List<MediaItem> items;
  final Set<String> recommendedWinnerIds;

  String get title => isDuplicateGroup ? 'Duplicate Copies' : 'Burst Shot';
}

@immutable
class PopGridCommitResult {
  const PopGridCommitResult({
    required this.stagedItems,
    required this.keptItems,
  });

  final List<MediaItem> stagedItems;
  final List<MediaItem> keptItems;
}

@immutable
class ShowdownCommitResult {
  const ShowdownCommitResult({
    required this.keptItems,
    required this.stagedItems,
  });

  final List<MediaItem> keptItems;
  final List<MediaItem> stagedItems;
}

/// Isolated 3-tier LRU thumbnail & HD preview cache with per-tier request deduplication.
class ThumbnailCache {
  ThumbnailCache(
    this._repository, {
    TieredImageCache? tieredCache,
  }) : _tieredCache = tieredCache ?? TieredImageCache();

  final GalleryRepository _repository;
  final TieredImageCache _tieredCache;
  final Map<TieredImageKey, Future<Uint8List?>> _inFlight =
      <TieredImageKey, Future<Uint8List?>>{};

  /// Strictly looks up `(mediaId, tier)`. A `micro` hit NEVER satisfies `grid`/`preview`.
  Uint8List? getCached(String mediaId, {ImageTier tier = ImageTier.preview}) {
    return _tieredCache.get(mediaId, tier);
  }

  /// Returns the sharpest already-cached image purely for instant progressive placeholder painting.
  Uint8List? getBestPlaceholder(String mediaId) {
    return _tieredCache.get(mediaId, ImageTier.preview) ??
        _tieredCache.get(mediaId, ImageTier.grid) ??
        _tieredCache.get(mediaId, ImageTier.micro);
  }

  Future<Uint8List?> load(
    String mediaId, {
    ImageTier tier = ImageTier.preview,
    int originalWidth = 0,
    int originalHeight = 0,
  }) {
    final cached = _tieredCache.get(mediaId, tier);
    if (cached != null) {
      return SynchronousFuture<Uint8List?>(cached);
    }

    final key = TieredImageKey(mediaId, tier);
    final existing = _inFlight[key];
    if (existing != null) {
      return existing;
    }

    final future = _fetchAndCache(
      key,
      originalWidth: originalWidth,
      originalHeight: originalHeight,
    );
    _inFlight[key] = future;
    return future;
  }

  Future<Uint8List?> _fetchAndCache(
    TieredImageKey key, {
    required int originalWidth,
    required int originalHeight,
  }) async {
    try {
      final bytes = await _repository.getTieredImageBytes(
        key.mediaId,
        tier: key.tier,
        originalWidth: originalWidth,
        originalHeight: originalHeight,
      );
      if (bytes != null && bytes.isNotEmpty) {
        _tieredCache.put(key.mediaId, key.tier, bytes);
      }
      return bytes;
    } catch (_) {
      return null;
    } finally {
      final _ = _inFlight.remove(key);
    }
  }

  void preloadTier(Iterable<MediaItem> items, ImageTier tier) {
    for (final item in items) {
      if (_tieredCache.contains(item.id, tier)) {
        continue;
      }
      unawaited(
        load(
          item.id,
          tier: tier,
          originalWidth: item.width,
          originalHeight: item.height,
        ),
      );
    }
  }

  void removeIds(Iterable<String> mediaIds) {
    _tieredCache.removeIds(mediaIds);
  }

  void clear() {
    _tieredCache.clear();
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
    this.fromBossFight = false,
  });

  final MediaItem item;
  final SwipeActionType action;
  final bool fromBossFight;
}

@immutable
class FeedbackChipEvent {
  const FeedbackChipEvent({
    required this.text,
    required this.isPositive,
    required this.nonce,
  });

  final String text;
  final bool isPositive;
  final int nonce;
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
    this.reviewedIds = const <String>{},
    this.lifetimeStats = LifetimeStats.empty,
    this.progression = ProgressionStats.empty,
    this.activeMode = CleanupMode.lightTable,
    this.sortMode = DeckSortMode.smartPurge,
    this.smartMlBoostEnabled = true,
    this.neuralEmbeddingsEnabled = true,
    this.isNeuralScanPaused = false,
    this.embeddingEngineStatus = EmbeddingEngineStatus.uninitialized,
    this.indexingProgress = IndexingProgress.idle,
    this.neuralIndexingProgress = IndexingProgress.idle,
    this.indexedPhotoCount = 0,
    this.preferenceWeights = const <String, PreferenceWeight>{},
    this.currentCombo = 0,
    this.popSelectedIds = const <String>{},
    this.activeShowdownGroupId,
    this.showdownWinnerIds = const <String>{},
    this.bossTargetBytes = 0,
    this.bossDamageBytes = 0,
    this.lastFeedback,
    this.errorMessage,
  });

  static const int bossCapBytes = 500 * 1024 * 1024;
  static const int heavyBytesThreshold = 8 * 1024 * 1024;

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
  final Set<String> reviewedIds;
  final LifetimeStats lifetimeStats;
  final ProgressionStats progression;
  final CleanupMode activeMode;
  final DeckSortMode sortMode;
  final bool smartMlBoostEnabled;
  final bool neuralEmbeddingsEnabled;
  final bool isNeuralScanPaused;
  final EmbeddingEngineStatus embeddingEngineStatus;
  final IndexingProgress indexingProgress;
  final IndexingProgress neuralIndexingProgress;
  final int indexedPhotoCount;
  final Map<String, PreferenceWeight> preferenceWeights;
  final int currentCombo;
  final Set<String> popSelectedIds;
  final String? activeShowdownGroupId;
  final Set<String> showdownWinnerIds;
  final int bossTargetBytes;
  final int bossDamageBytes;
  final FeedbackChipEvent? lastFeedback;
  final String? errorMessage;

  MediaItem? get currentCard => deck.isEmpty ? null : deck.first;

  int get stagedCount => trashTray.length;

  int get stagedBytes =>
      trashTray.fold<int>(0, (sum, item) => sum + item.sizeBytes);

  bool get canUndo => undoStack.isNotEmpty;

  List<MediaItem> get highConfidenceJunkItems => deck
      .where((item) => (item.analysis?.cullScore ?? 0) >= 80)
      .toList(growable: false);

  int get quickSweepCount => highConfidenceJunkItems.length;

  int get quickSweepBytes =>
      highConfidenceJunkItems.fold<int>(0, (sum, item) => sum + item.sizeBytes);

  bool get canQuickSweep => quickSweepCount >= 3;

  List<MediaItem> get popGridBoard => deck.take(4).toList(growable: false);

  List<MediaCluster> get availableClusters {
    final grouped = <String, List<MediaItem>>{};
    final isDupMap = <String, bool>{};

    for (final item in deck) {
      final analysis = item.analysis;
      if (analysis == null) {
        continue;
      }
      final burstId = analysis.burstGroupId;
      final dupId = analysis.duplicateGroupId;
      if (burstId != null && burstId.isNotEmpty) {
        grouped.putIfAbsent(burstId, () => <MediaItem>[]).add(item);
        isDupMap[burstId] = false;
      } else if (dupId != null && dupId.isNotEmpty) {
        grouped.putIfAbsent(dupId, () => <MediaItem>[]).add(item);
        isDupMap[dupId] = true;
      }
    }

    final clusters = <MediaCluster>[];
    for (final entry in grouped.entries) {
      if (entry.value.length < 2) {
        continue;
      }
      final isDup = isDupMap[entry.key] ?? false;
      final sortedItems = List<MediaItem>.of(entry.value)
        ..sort((a, b) {
          final aBest = isDup
              ? !(a.analysis?.isDuplicate ?? false)
              : (a.analysis?.isBurstBest ?? false);
          final bBest = isDup
              ? !(b.analysis?.isDuplicate ?? false)
              : (b.analysis?.isBurstBest ?? false);
          if (aBest != bBest) {
            return aBest ? -1 : 1;
          }
          final aVar = a.analysis?.laplacianVar ?? 0;
          final bVar = b.analysis?.laplacianVar ?? 0;
          return bVar.compareTo(aVar);
        });

      final recommended = <String>{};
      for (final item in sortedItems) {
        final isRec = isDup
            ? !(item.analysis?.isDuplicate ?? false)
            : (item.analysis?.isBurstBest ?? false);
        if (isRec) {
          recommended.add(item.id);
        }
      }
      if (recommended.isEmpty) {
        recommended.add(sortedItems.first.id);
      }

      clusters.add(
        MediaCluster(
          groupId: entry.key,
          isDuplicateGroup: isDup,
          items: sortedItems,
          recommendedWinnerIds: recommended,
        ),
      );
    }

    clusters.sort((a, b) => b.items.length.compareTo(a.items.length));
    return clusters;
  }

  MediaCluster? get activeCluster {
    final clusters = availableClusters;
    if (clusters.isEmpty) {
      return null;
    }
    if (activeShowdownGroupId != null) {
      for (final cluster in clusters) {
        if (cluster.groupId == activeShowdownGroupId) {
          return cluster;
        }
      }
    }
    return clusters.first;
  }

  List<MediaItem> get bossFightQueue {
    final heavy = deck
        .where(
          (item) =>
              (item.analysis?.isHeavyHitter ?? false) ||
              item.isVideo ||
              item.sizeBytes >= heavyBytesThreshold,
        )
        .toList();
    final source = heavy.isNotEmpty ? heavy : List<MediaItem>.of(deck);
    source.sort((a, b) {
      final sizeCompare = b.sizeBytes.compareTo(a.sizeBytes);
      if (sizeCompare != 0) {
        return sizeCompare;
      }
      return b.createdAt.compareTo(a.createdAt);
    });
    return source;
  }

  int get bossCurrentHpBytes =>
      (bossTargetBytes - bossDamageBytes).clamp(0, bossTargetBytes);

  double get bossHpFraction =>
      bossTargetBytes <= 0 ? 0.0 : bossCurrentHpBytes / bossTargetBytes;

  bool get isBossDefeated => bossTargetBytes > 0 && bossCurrentHpBytes == 0;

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
    Set<String>? reviewedIds,
    LifetimeStats? lifetimeStats,
    ProgressionStats? progression,
    CleanupMode? activeMode,
    DeckSortMode? sortMode,
    bool? smartMlBoostEnabled,
    bool? neuralEmbeddingsEnabled,
    bool? isNeuralScanPaused,
    EmbeddingEngineStatus? embeddingEngineStatus,
    IndexingProgress? indexingProgress,
    IndexingProgress? neuralIndexingProgress,
    int? indexedPhotoCount,
    Map<String, PreferenceWeight>? preferenceWeights,
    int? currentCombo,
    Set<String>? popSelectedIds,
    String? activeShowdownGroupId,
    bool clearActiveShowdownGroupId = false,
    Set<String>? showdownWinnerIds,
    int? bossTargetBytes,
    int? bossDamageBytes,
    FeedbackChipEvent? lastFeedback,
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
      reviewedIds: reviewedIds ?? this.reviewedIds,
      lifetimeStats: lifetimeStats ?? this.lifetimeStats,
      progression: progression ?? this.progression,
      activeMode: activeMode ?? this.activeMode,
      sortMode: sortMode ?? this.sortMode,
      smartMlBoostEnabled: smartMlBoostEnabled ?? this.smartMlBoostEnabled,
      neuralEmbeddingsEnabled:
          neuralEmbeddingsEnabled ?? this.neuralEmbeddingsEnabled,
      isNeuralScanPaused: isNeuralScanPaused ?? this.isNeuralScanPaused,
      embeddingEngineStatus:
          embeddingEngineStatus ?? this.embeddingEngineStatus,
      indexingProgress: indexingProgress ?? this.indexingProgress,
      neuralIndexingProgress:
          neuralIndexingProgress ?? this.neuralIndexingProgress,
      indexedPhotoCount: indexedPhotoCount ?? this.indexedPhotoCount,
      preferenceWeights: preferenceWeights ?? this.preferenceWeights,
      currentCombo: currentCombo ?? this.currentCombo,
      popSelectedIds: popSelectedIds ?? this.popSelectedIds,
      activeShowdownGroupId: clearActiveShowdownGroupId
          ? null
          : (activeShowdownGroupId ?? this.activeShowdownGroupId),
      showdownWinnerIds: showdownWinnerIds ?? this.showdownWinnerIds,
      bossTargetBytes: bossTargetBytes ?? this.bossTargetBytes,
      bossDamageBytes: bossDamageBytes ?? this.bossDamageBytes,
      lastFeedback: lastFeedback ?? this.lastFeedback,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class DeckController extends Notifier<DeckState> {
  static const int _pageSize = 60;
  static const int _minInitialBuffer = 20;
  static const int _prefetchThreshold = 15;
  static const int _tier2LookaheadCount = 25;
  static const Duration _comboWindow = Duration(seconds: 3);

  late GalleryRepository _gallery;
  late ReviewStore _store;
  late GalleryIndexer _indexer;
  late MlSignalProvider _mlProvider;
  late EmbeddingProvider _embeddingProvider;

  /// Authoritative synchronous exclusion set (kept + trashed) preventing repeats.
  final Set<String> _reviewedIds = <String>{};
  final Set<String> _bossDamagedIds = <String>{};

  int _nextPage = 0;
  int _loadGeneration = 0;
  int _tier2Generation = 0;
  int _feedbackNonce = 0;
  DateTime? _lastDecisionAt;
  Future<void>? _tier2InFlight;
  Future<void> _dbChain = Future<void>.value();

  @override
  DeckState build() {
    _gallery = ref.watch(galleryRepositoryProvider);
    _store = ref.watch(reviewStoreProvider);
    _indexer = ref.watch(galleryIndexerProvider);
    _mlProvider = ref.watch(mlSignalProvider);
    _embeddingProvider = ref.watch(embeddingProvider);

    ref.onDispose(() {
      _loadGeneration += 1;
      _tier2Generation += 1;
      _tier2InFlight = null;
      _indexer.cancel();
    });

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

  Set<String> _stagedTrashIds() =>
      state.trashTray.map((item) => item.id).toSet();

  /// Filters out every reviewed or staged photo and deduplicates strictly by media ID.
  List<MediaItem> _sanitizeDeck(
    Iterable<MediaItem> candidates, {
    Set<String>? extraExcluded,
  }) {
    final staged = _stagedTrashIds();
    final seen = <String>{};
    final result = <MediaItem>[];

    for (final item in candidates) {
      if (_reviewedIds.contains(item.id) ||
          staged.contains(item.id) ||
          (extraExcluded != null && extraExcluded.contains(item.id)) ||
          !seen.add(item.id)) {
        continue;
      }
      result.add(item);
    }
    return result;
  }

  FeedbackChipEvent _nextFeedback(String text, {required bool isPositive}) {
    _feedbackNonce += 1;
    return FeedbackChipEvent(
      text: text,
      isPositive: isPositive,
      nonce: _feedbackNonce,
    );
  }

  int _registerDecision({int count = 1}) {
    final now = DateTime.now();
    final prev = _lastDecisionAt;
    final withinWindow = prev != null && now.difference(prev) <= _comboWindow;
    final nextCombo = withinWindow ? state.currentCombo + count : count;
    _lastDecisionAt = now;

    if (nextCombo > state.progression.bestCombo) {
      final updatedProg = state.progression.copyWith(bestCombo: nextCombo);
      state = state.copyWith(progression: updatedProg);
      unawaited(_enqueueDb(() => _store.updateBestCombo(nextCombo)));
    }
    return nextCombo;
  }

  Future<void> _recordAdaptiveFeedback(
    MediaItem item, {
    required bool isRescue,
  }) async {
    final analysis = item.analysis;
    if (analysis == null) {
      return;
    }
    final featureKeys = AdaptiveLearner.extractFeatureKeys(
      sceneLabels: analysis.sceneLabels,
      primaryBadge: analysis.primaryBadge,
      albumName: item.albumName,
    );
    if (featureKeys.isEmpty) {
      return;
    }
    final updates = AdaptiveLearner.applyFeedback(
      existingWeights: state.preferenceWeights,
      featureKeys: featureKeys,
      isRescue: isRescue,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (updates.isEmpty) {
      return;
    }
    final nextWeights = Map<String, PreferenceWeight>.of(state.preferenceWeights);
    for (final entry in updates) {
      nextWeights[entry.featureKey] = entry;
    }
    state = state.copyWith(preferenceWeights: nextWeights);
    await _enqueueDb(() => _store.upsertPreferenceWeights(updates));
  }

  /// Explicitly teaches the on-device Adaptive Learner that the user rescued
  /// an AI-suggested photo from Auto-Pilot.
  Future<void> recordAutopilotRescue(MediaItem item) async {
    await _recordAdaptiveFeedback(item, isRescue: true);
  }

  Future<void> initialize() async {
    state = state.copyWith(isInitializing: true, clearError: true);
    try {
      final results = await Future.wait<Object?>(<Future<Object?>>[
        _gallery.getPermissionStatus(),
        _store.getLifetimeStats(),
        _store.getPreference(ReviewDatabase.prefSmartMlBoost),
        _store.getPreference(ReviewDatabase.prefNeuralEmbeddings),
        _store.getIndexedAnalysisCount(),
        _store.getReviewedMediaIds(),
        _store.getProgressionStats(),
        _store.getAllPreferenceWeights(),
      ]);
      final permission = results[0]! as GalleryPermissionStatus;
      final stats = results[1]! as LifetimeStats;
      final mlPref = results[2] as String?;
      final neuralPref = results[3] as String?;
      final indexedCount = (results[4] as int?) ?? 0;
      final reviewedFromDb = results[5]! as Set<String>;
      final progression = results[6]! as ProgressionStats;
      final preferenceWeights =
          (results[7] as Map<String, PreferenceWeight>?) ??
          const <String, PreferenceWeight>{};
      final mlEnabled = mlPref == null ? true : mlPref != 'false';
      final neuralEnabled = neuralPref == null ? true : neuralPref != 'false';

      _reviewedIds.addAll(reviewedFromDb);

      state = state.copyWith(
        permissionStatus: permission,
        lifetimeStats: stats,
        smartMlBoostEnabled: mlEnabled,
        neuralEmbeddingsEnabled: neuralEnabled,
        embeddingEngineStatus: _embeddingProvider.engineStatus,
        indexedPhotoCount: indexedCount,
        reviewedIds: Set<String>.unmodifiable(_reviewedIds),
        progression: progression,
        preferenceWeights: preferenceWeights,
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
    _tier2Generation += 1;
    _tier2InFlight = null;
    _indexer.cancel();
    _nextPage = 0;
    _bossDamagedIds.clear();

    state = state.copyWith(
      selectedAlbum: album,
      deck: const <MediaItem>[],
      undoStack: const <SwipeHistoryEntry>[],
      popSelectedIds: const <String>{},
      clearActiveShowdownGroupId: true,
      showdownWinnerIds: const <String>{},
      bossTargetBytes: 0,
      bossDamageBytes: 0,
      hasMorePages: true,
      isLoadingAlbum: true,
      isLoadingMore: false,
      indexingProgress: IndexingProgress.idle,
      neuralIndexingProgress: IndexingProgress.idle,
      clearError: true,
    );

    try {
      final dbReviewed = await _store.getReviewedMediaIds();
      _reviewedIds.addAll(dbReviewed);
      final excludedIds = <String>{..._reviewedIds, ..._stagedTrashIds()};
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

      final cachedAnalyses = await _store.getAnalysesForIds(
        loaded.map((item) => item.id),
      );
      if (generation != _loadGeneration) {
        return;
      }

      final hydrated = loaded.map((item) {
        final analysis = cachedAnalyses[item.id];
        if (analysis != null && analysis.modifiedAt == item.modifiedAtMs) {
          return item.copyWith(analysis: analysis);
        }
        return item;
      }).toList();

      final sanitized = _sanitizeDeck(hydrated);
      final sorted = _sortDeck(sanitized, state.sortMode);

      state = state.copyWith(
        deck: sorted,
        reviewedIds: Set<String>.unmodifiable(_reviewedIds),
        hasMorePages: hasMore,
        isLoadingAlbum: false,
      );

      _syncShowdownSelection();
      if (state.activeMode == CleanupMode.bossFight) {
        _ensureBossTargetInitialized();
      }
      _startBackgroundIndexing(sorted, generation);
      unawaited(enrichUpcomingTier2());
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

  void _startBackgroundIndexing(List<MediaItem> items, int generation) {
    final safeItems = _sanitizeDeck(items);
    if (safeItems.isEmpty) {
      return;
    }
    unawaited(
      _indexer
          .indexItems(
            items: safeItems,
            onProgress: (progress) {
              if (generation != _loadGeneration) {
                return;
              }
              state = state.copyWith(indexingProgress: progress);
            },
            onBatchUpdated: (analyses) {
              if (generation != _loadGeneration) {
                return;
              }
              _applyAnalysisUpdates(analyses);
            },
          )
          .then((_) {
            if (generation != _loadGeneration ||
                !state.neuralEmbeddingsEnabled ||
                state.isNeuralScanPaused) {
              return;
            }
            _startNeuralIndexing(state.deck, generation);
          }),
    );
  }

  void _startNeuralIndexing(List<MediaItem> items, int generation) {
    final safeItems = _sanitizeDeck(items);
    if (safeItems.isEmpty ||
        !state.neuralEmbeddingsEnabled ||
        state.isNeuralScanPaused) {
      return;
    }
    unawaited(
      _indexer.indexNeuralEmbeddings(
        items: safeItems,
        isPaused: () =>
            state.isNeuralScanPaused || !state.neuralEmbeddingsEnabled,
        onProgress: (progress) {
          if (generation != _loadGeneration) {
            return;
          }
          state = state.copyWith(
            neuralIndexingProgress: progress,
            embeddingEngineStatus: _embeddingProvider.engineStatus,
          );
        },
        onBatchUpdated: (analyses) {
          if (generation != _loadGeneration) {
            return;
          }
          _applyAnalysisUpdates(analyses);
        },
      ),
    );
  }

  void toggleNeuralScanPause() {
    final nextPaused = !state.isNeuralScanPaused;
    state = state.copyWith(isNeuralScanPaused: nextPaused);
    if (nextPaused) {
      _indexer.cancelNeural();
    } else if (state.neuralEmbeddingsEnabled) {
      _startNeuralIndexing(state.deck, _loadGeneration);
    }
  }

  void _applyAnalysisUpdates(
    Map<String, AnalysisResult> updates, {
    bool preserveTopCard = true,
  }) {
    if (updates.isEmpty) {
      return;
    }

    // Never allow background Tier 1 / Neural batches to re-introduce reviewed/staged items.
    final safeDeck = _sanitizeDeck(state.deck).map((item) {
      final analysis = updates[item.id];
      return analysis != null ? item.copyWith(analysis: analysis) : item;
    }).toList();

    final List<MediaItem> nextDeck;
    if (preserveTopCard && safeDeck.length > 1) {
      nextDeck = <MediaItem>[
        safeDeck.first,
        ..._sortDeck(safeDeck.sublist(1), state.sortMode),
      ];
    } else if (!preserveTopCard) {
      nextDeck = _sortDeck(safeDeck, state.sortMode);
    } else {
      nextDeck = safeDeck;
    }

    state = state.copyWith(deck: nextDeck);
    _syncShowdownSelection();
    unawaited(_refreshIndexedCount());
    unawaited(enrichUpcomingTier2());
  }

  Future<void> _refreshIndexedCount() async {
    try {
      final count = await _store.getIndexedAnalysisCount();
      state = state.copyWith(indexedPhotoCount: count);
    } catch (_) {
      // Non-critical display metric.
    }
  }

  /// Lazily runs Tier 2 ML Kit signals (Faces, OCR, Image Labeling) on the next 25 unreviewed cards.
  Future<void> enrichUpcomingTier2() {
    if (!state.smartMlBoostEnabled || state.deck.isEmpty) {
      return Future<void>.value();
    }
    final active = _tier2InFlight;
    if (active != null) {
      return active;
    }

    final generation = _tier2Generation;
    final future = _runTier2Lookahead(generation);
    _tier2InFlight = future;
    return future.whenComplete(() {
      if (identical(_tier2InFlight, future)) {
        _tier2InFlight = null;
      }
    });
  }

  Future<void> _runTier2Lookahead(int generation) async {
    final candidates = _sanitizeDeck(state.deck)
        .take(_tier2LookaheadCount)
        .where(
          (item) => item.analysis != null && item.analysis!.tierCompleted < 2,
        )
        .toList(growable: false);

    for (final item in candidates) {
      if (generation != _tier2Generation || !state.smartMlBoostEnabled) {
        break;
      }
      if (_reviewedIds.contains(item.id) ||
          _stagedTrashIds().contains(item.id)) {
        continue;
      }
      final existing = item.analysis;
      if (existing == null || existing.tierCompleted >= 2) {
        continue;
      }

      final signals = await _mlProvider.analyze(
        item,
        stdLuma: existing.stdLuma,
      );
      if (generation != _tier2Generation || !state.smartMlBoostEnabled) {
        break;
      }

      final merged = GalleryIndexer.mergeTier2Signals(
        item: item,
        existing: existing,
        signals: signals,
        now: DateTime.now(),
        preferenceWeights: state.preferenceWeights,
      );

      final updatedMap = <String, AnalysisResult>{item.id: merged};
      final clusterUpdates = _reclusterGroupsIfNeeded(item, merged);
      updatedMap.addAll(clusterUpdates);

      await _enqueueDb(
        () => _store.upsertAnalysisBatch(updatedMap.values.toList()),
      );

      if (generation != _tier2Generation) {
        break;
      }

      // Always sanitize against authoritative _reviewedIds + staged trashTray.
      final updatedDeck = _sanitizeDeck(state.deck).map((deckItem) {
        final nextAnalysis = updatedMap[deckItem.id];
        return nextAnalysis != null
            ? deckItem.copyWith(analysis: nextAnalysis)
            : deckItem;
      }).toList();
      final nextDeck = updatedDeck.length > 1
          ? <MediaItem>[
              updatedDeck.first,
              ..._sortDeck(updatedDeck.sublist(1), state.sortMode),
            ]
          : updatedDeck;
      state = state.copyWith(deck: nextDeck);
      _syncShowdownSelection();
    }
  }

  Map<String, AnalysisResult> _reclusterGroupsIfNeeded(
    MediaItem updatedItem,
    AnalysisResult updatedAnalysis,
  ) {
    final updates = <String, AnalysisResult>{};
    final now = DateTime.now();

    // 1. Burst cluster re-crown when eye/smile signals arrive.
    final burstGroupId = updatedAnalysis.burstGroupId;
    if (burstGroupId != null) {
      final groupItems = _sanitizeDeck(state.deck).where((entry) {
        if (entry.id == updatedItem.id) {
          return true;
        }
        return entry.analysis?.burstGroupId == burstGroupId;
      }).toList();

      if (groupItems.length >= 2) {
        final candidates = <ClusterCandidate>[];
        final itemById = <String, MediaItem>{};
        final analysisById = <String, AnalysisResult>{};

        for (final entry in groupItems) {
          final analysis =
              entry.id == updatedItem.id ? updatedAnalysis : entry.analysis!;
          itemById[entry.id] = entry;
          analysisById[entry.id] = analysis;
          candidates.add(
            ClusterCandidate(
              id: entry.id,
              dHash: analysis.dHash,
              createdAtMs: entry.createdAt.millisecondsSinceEpoch,
              width: entry.width,
              height: entry.height,
              laplacianVar: analysis.laplacianVar,
              eyesOpenProb: analysis.eyesOpenProb,
              smileProb: analysis.smileProb,
            ),
          );
        }

        final assignments = BurstClusterer.cluster(candidates);
        for (final entry in assignments.entries) {
          final id = entry.key;
          final assignment = entry.value;
          final base = analysisById[id]!;
          if (base.isBurstBest == assignment.isBurstBest &&
              base.isDuplicate == assignment.isDuplicate &&
              base.duplicateCopyIndex == assignment.duplicateCopyIndex) {
            continue;
          }
          final item = itemById[id]!;
          final rescored = GalleryIndexer.mergeTier2Signals(
            item: item,
            existing: base.copyWith(
              burstGroupId: assignment.burstGroupId,
              clearBurstGroupId: assignment.burstGroupId == null,
              isBurstBest: assignment.isBurstBest,
              isDuplicate: assignment.isDuplicate,
              duplicateGroupId: assignment.duplicateGroupId,
              clearDuplicateGroupId: assignment.duplicateGroupId == null,
              duplicateCopyIndex: assignment.duplicateCopyIndex,
              duplicateCopyCount: assignment.duplicateCopyCount,
            ),
            signals: base.toTier2Signals(),
            now: now,
            preferenceWeights: state.preferenceWeights,
          );
          updates[id] = rescored.copyWith(tierCompleted: base.tierCompleted);
        }
      }
    }

    // 2. Semantic lookalike cluster re-crown when eye/smile signals arrive.
    final semGroupId = updatedAnalysis.semanticClusterId;
    if (semGroupId != null) {
      final groupItems = _sanitizeDeck(state.deck).where((entry) {
        if (entry.id == updatedItem.id) {
          return true;
        }
        return entry.analysis?.semanticClusterId == semGroupId;
      }).toList();

      if (groupItems.length >= 2) {
        final candidates = <SemanticCandidate>[];
        final itemById = <String, MediaItem>{};
        final analysisById = <String, AnalysisResult>{};

        for (final entry in groupItems) {
          final analysis =
              updates[entry.id] ??
              (entry.id == updatedItem.id ? updatedAnalysis : entry.analysis!);
          final vec = analysis.embeddingVec;
          if (vec == null || vec.isEmpty) {
            continue;
          }
          itemById[entry.id] = entry;
          analysisById[entry.id] = analysis;
          candidates.add(
            SemanticCandidate(
              id: entry.id,
              embeddingVec: vec,
              createdAtMs: entry.createdAt.millisecondsSinceEpoch,
              width: entry.width,
              height: entry.height,
              laplacianVar: analysis.laplacianVar,
              meanLuma: analysis.meanLuma,
              stdLuma: analysis.stdLuma,
              eyesOpenProb: analysis.eyesOpenProb,
              smileProb: analysis.smileProb,
              burstGroupId: analysis.burstGroupId,
              duplicateGroupId: analysis.duplicateGroupId,
            ),
          );
        }

        if (candidates.length >= 2) {
          final assignments = SemanticClusterer.cluster(candidates);
          for (final entry in assignments.entries) {
            final id = entry.key;
            final assignment = entry.value;
            final base = analysisById[id]!;
            if (base.isClusterBest == assignment.isClusterBest &&
                base.clusterBestMediaId == assignment.clusterBestMediaId) {
              continue;
            }
            final item = itemById[id]!;
            final rescored = GalleryIndexer.mergeTier2Signals(
              item: item,
              existing: base.copyWith(
                semanticClusterId: assignment.semanticClusterId,
                clearSemanticClusterId: assignment.semanticClusterId == null,
                isClusterBest: assignment.isClusterBest,
                clusterBestMediaId: assignment.clusterBestMediaId,
                clearClusterBestMediaId: assignment.clusterBestMediaId == null,
              ),
              signals: base.toTier2Signals(),
              now: now,
              preferenceWeights: state.preferenceWeights,
            );
            updates[id] = rescored.copyWith(tierCompleted: base.tierCompleted);
          }
        }
      }
    }

    return updates;
  }

  // ---------------------------------------------------------------------------
  // Modes & Gamification Controls
  // ---------------------------------------------------------------------------

  void setMode(CleanupMode mode) {
    if (state.activeMode == mode) {
      return;
    }
    state = state.copyWith(
      activeMode: mode,
      popSelectedIds: const <String>{},
    );
    if (mode == CleanupMode.burstShowdown) {
      _syncShowdownSelection(forceReset: true);
    } else if (mode == CleanupMode.bossFight) {
      _ensureBossTargetInitialized();
    } else if (mode == CleanupMode.autoPilot &&
        state.neuralEmbeddingsEnabled &&
        !state.isNeuralScanPaused &&
        !state.neuralIndexingProgress.isRunning) {
      _startNeuralIndexing(state.deck, _loadGeneration);
    }
  }

  void _ensureBossTargetInitialized() {
    if (state.bossTargetBytes > 0) {
      return;
    }
    final total = state.bossFightQueue.fold<int>(
      0,
      (sum, item) => sum + item.sizeBytes,
    );
    if (total <= 0) {
      return;
    }
    state = state.copyWith(
      bossTargetBytes: math.min(DeckState.bossCapBytes, total),
      bossDamageBytes: 0,
    );
  }

  void _syncShowdownSelection({bool forceReset = false}) {
    final cluster = state.activeCluster;
    if (cluster == null) {
      if (state.activeShowdownGroupId != null ||
          state.showdownWinnerIds.isNotEmpty) {
        state = state.copyWith(
          clearActiveShowdownGroupId: true,
          showdownWinnerIds: const <String>{},
        );
      }
      return;
    }

    final clusterChanged = state.activeShowdownGroupId != cluster.groupId;
    final validMembers = cluster.items.map((item) => item.id).toSet();
    final currentWinners = state.showdownWinnerIds
        .where(validMembers.contains)
        .toSet();

    if (forceReset || clusterChanged || currentWinners.isEmpty) {
      state = state.copyWith(
        activeShowdownGroupId: cluster.groupId,
        showdownWinnerIds: Set<String>.of(cluster.recommendedWinnerIds),
      );
    } else if (currentWinners.length != state.showdownWinnerIds.length) {
      state = state.copyWith(showdownWinnerIds: currentWinners);
    }
  }

  void scrubToCard(String mediaId) {
    final index = state.deck.indexWhere((item) => item.id == mediaId);
    if (index <= 0) {
      return;
    }
    final rotated = <MediaItem>[
      ...state.deck.sublist(index),
      ...state.deck.sublist(0, index),
    ];
    state = state.copyWith(deck: _sanitizeDeck(rotated));
  }

  void togglePopSelection(String mediaId) {
    final boardIds = state.popGridBoard.map((item) => item.id).toSet();
    if (!boardIds.contains(mediaId)) {
      return;
    }
    final next = Set<String>.of(state.popSelectedIds);
    if (!next.remove(mediaId)) {
      next.add(mediaId);
    }
    state = state.copyWith(popSelectedIds: next);
  }

  Future<PopGridCommitResult> commitPopGridBoard() async {
    final board = state.popGridBoard;
    if (board.isEmpty) {
      return const PopGridCommitResult(
        stagedItems: <MediaItem>[],
        keptItems: <MediaItem>[],
      );
    }

    final poppedIds = state.popSelectedIds;
    final stagedItems = <MediaItem>[];
    final keptItems = <MediaItem>[];
    for (final item in board) {
      if (poppedIds.contains(item.id)) {
        stagedItems.add(item);
      } else {
        keptItems.add(item);
      }
    }

    final boardIds = board.map((item) => item.id).toSet();
    for (final item in keptItems) {
      _reviewedIds.add(item.id);
    }

    final nextDeck = _sanitizeDeck(state.deck, extraExcluded: boardIds);
    final nextTray = _sortedNewestFirst(<MediaItem>[
      ...state.trashTray.where((existing) => !boardIds.contains(existing.id)),
      ...stagedItems,
    ]);
    final newUndo = <SwipeHistoryEntry>[
      ...keptItems.reversed.map(
        (item) => SwipeHistoryEntry(item: item, action: SwipeActionType.keep),
      ),
      ...stagedItems.reversed.map(
        (item) => SwipeHistoryEntry(item: item, action: SwipeActionType.trash),
      ),
    ];
    final stagedBytes = stagedItems.fold<int>(0, (s, i) => s + i.sizeBytes);
    final nextCombo = _registerDecision(count: board.length);

    state = state.copyWith(
      deck: nextDeck,
      trashTray: nextTray,
      undoStack: <SwipeHistoryEntry>[...state.undoStack, ...newUndo],
      reviewedIds: Set<String>.unmodifiable(_reviewedIds),
      popSelectedIds: const <String>{},
      currentCombo: nextCombo,
      lastFeedback: stagedItems.isNotEmpty
          ? _nextFeedback(
              '+${ByteFormatter.format(stagedBytes)}',
              isPositive: false,
            )
          : _nextFeedback('Vaulted ${keptItems.length}', isPositive: true),
    );

    if (keptItems.isNotEmpty) {
      await _enqueueDb(
        () => _store.markMediaBatch(keptItems, ReviewStatus.kept),
      );
    }
    _syncShowdownSelection();
    unawaited(loadMoreIfNeeded());
    unawaited(enrichUpcomingTier2());
    return PopGridCommitResult(
      stagedItems: stagedItems,
      keptItems: keptItems,
    );
  }

  void toggleShowdownWinner(String mediaId) {
    final cluster = state.activeCluster;
    if (cluster == null) {
      return;
    }
    final memberIds = cluster.items.map((item) => item.id).toSet();
    if (!memberIds.contains(mediaId)) {
      return;
    }
    final next = Set<String>.of(state.showdownWinnerIds);
    if (next.contains(mediaId)) {
      if (next.length <= 1) {
        return; // Keep at least one winner selected in Showdown.
      }
      next.remove(mediaId);
    } else {
      next.add(mediaId);
    }
    state = state.copyWith(
      activeShowdownGroupId: cluster.groupId,
      showdownWinnerIds: next,
    );
  }

  Future<ShowdownCommitResult> commitShowdownCluster() async {
    final cluster = state.activeCluster;
    if (cluster == null) {
      return const ShowdownCommitResult(
        keptItems: <MediaItem>[],
        stagedItems: <MediaItem>[],
      );
    }

    final winners = state.showdownWinnerIds.isEmpty
        ? cluster.recommendedWinnerIds
        : state.showdownWinnerIds;

    final keptItems = <MediaItem>[];
    final stagedItems = <MediaItem>[];
    for (final item in cluster.items) {
      if (winners.contains(item.id)) {
        keptItems.add(item);
      } else {
        stagedItems.add(item);
      }
    }
    if (keptItems.isEmpty && cluster.items.isNotEmpty) {
      keptItems.add(cluster.items.first);
      stagedItems.remove(cluster.items.first);
    }

    final clusterIds = cluster.items.map((item) => item.id).toSet();
    for (final item in keptItems) {
      _reviewedIds.add(item.id);
    }

    final nextDeck = _sanitizeDeck(state.deck, extraExcluded: clusterIds);
    final nextTray = _sortedNewestFirst(<MediaItem>[
      ...state.trashTray.where((existing) => !clusterIds.contains(existing.id)),
      ...stagedItems,
    ]);
    final newUndo = <SwipeHistoryEntry>[
      ...keptItems.reversed.map(
        (item) => SwipeHistoryEntry(item: item, action: SwipeActionType.keep),
      ),
      ...stagedItems.reversed.map(
        (item) => SwipeHistoryEntry(item: item, action: SwipeActionType.trash),
      ),
    ];
    final stagedBytes = stagedItems.fold<int>(0, (s, i) => s + i.sizeBytes);
    final nextCombo = _registerDecision(count: cluster.items.length);

    state = state.copyWith(
      deck: nextDeck,
      trashTray: nextTray,
      undoStack: <SwipeHistoryEntry>[...state.undoStack, ...newUndo],
      reviewedIds: Set<String>.unmodifiable(_reviewedIds),
      clearActiveShowdownGroupId: true,
      showdownWinnerIds: const <String>{},
      currentCombo: nextCombo,
      lastFeedback: stagedItems.isNotEmpty
          ? _nextFeedback(
              '+${ByteFormatter.format(stagedBytes)}',
              isPositive: false,
            )
          : _nextFeedback('Kept ${keptItems.length}', isPositive: true),
    );

    if (keptItems.isNotEmpty) {
      await _enqueueDb(
        () => _store.markMediaBatch(keptItems, ReviewStatus.kept),
      );
    }
    _syncShowdownSelection(forceReset: true);
    unawaited(loadMoreIfNeeded());
    unawaited(enrichUpcomingTier2());
    return ShowdownCommitResult(
      keptItems: keptItems,
      stagedItems: stagedItems,
    );
  }

  /// Stages an arbitrary item (used by Boss Fight, Light Table, and tests).
  MediaItem? stageItem(MediaItem item, {bool fromBossFight = false}) {
    final nextDeck = _sanitizeDeck(state.deck, extraExcluded: <String>{item.id});
    final nextTray = _sortedNewestFirst(<MediaItem>[
      ...state.trashTray.where((existing) => existing.id != item.id),
      item,
    ]);
    final nextUndo = <SwipeHistoryEntry>[
      ...state.undoStack,
      SwipeHistoryEntry(
        item: item,
        action: SwipeActionType.trash,
        fromBossFight: fromBossFight,
      ),
    ];
    final nextCombo = _registerDecision();
    var nextBossTarget = state.bossTargetBytes;
    var nextBossDamage = state.bossDamageBytes;
    if (fromBossFight) {
      if (nextBossTarget <= 0) {
        final total = state.bossFightQueue.fold<int>(
          0,
          (sum, entry) => sum + entry.sizeBytes,
        );
        nextBossTarget = math.min(DeckState.bossCapBytes, total);
      }
      if (_bossDamagedIds.add(item.id)) {
        nextBossDamage += item.sizeBytes;
      }
    }

    final feedbackText = fromBossFight
        ? '-${ByteFormatter.format(item.sizeBytes)}'
        : '+${ByteFormatter.format(item.sizeBytes)}';

    state = state.copyWith(
      deck: nextDeck,
      trashTray: nextTray,
      undoStack: nextUndo,
      currentCombo: nextCombo,
      bossTargetBytes: nextBossTarget,
      bossDamageBytes: nextBossDamage,
      lastFeedback: _nextFeedback(feedbackText, isPositive: false),
    );

    final analysis = item.analysis;
    if (analysis != null &&
        AdaptiveLearner.shouldRecordManualTrash(
          cullScore: analysis.cullScore,
          ocrCategory: analysis.ocrCategory,
        )) {
      unawaited(_recordAdaptiveFeedback(item, isRescue: false));
    }

    _syncShowdownSelection();
    unawaited(loadMoreIfNeeded());
    unawaited(enrichUpcomingTier2());
    return item;
  }

  /// Safely stages a batch of selected items into the Trash Tray (used by Auto-Pilot).
  void stageBatchItems(List<MediaItem> items) {
    if (items.isEmpty) {
      return;
    }
    final batchIds = items.map((item) => item.id).toSet();
    final nextDeck = _sanitizeDeck(state.deck, extraExcluded: batchIds);
    final nextTray = _sortedNewestFirst(<MediaItem>[
      ...state.trashTray.where((existing) => !batchIds.contains(existing.id)),
      ...items,
    ]);
    final addedUndo = items.reversed.map(
      (item) => SwipeHistoryEntry(item: item, action: SwipeActionType.trash),
    );
    final stagedBytes = items.fold<int>(0, (s, i) => s + i.sizeBytes);
    final nextCombo = _registerDecision(count: items.length);

    state = state.copyWith(
      deck: nextDeck,
      trashTray: nextTray,
      undoStack: <SwipeHistoryEntry>[...state.undoStack, ...addedUndo],
      currentCombo: nextCombo,
      lastFeedback: _nextFeedback(
        '+${ByteFormatter.format(stagedBytes)}',
        isPositive: false,
      ),
    );
    _syncShowdownSelection();
  }

  /// Stages [items] into the Trash Tray and invokes Cull's single native
  /// Android batch Recycle Bin request. Cancelling preserves items in Trash Tray.
  Future<TrashCommitResult> stageBatchAndCommitTrash(
    List<MediaItem> items,
  ) async {
    if (items.isNotEmpty) {
      stageBatchItems(items);
    }
    return commitTrash();
  }

  /// Permanently marks an arbitrary item as kept in memory AND SQLite.
  Future<MediaItem?> keepItem(MediaItem item) async {
    // Authoritative synchronous guard BEFORE any async write.
    _reviewedIds.add(item.id);
    final nextDeck = _sanitizeDeck(state.deck, extraExcluded: <String>{item.id});
    final nextUndo = <SwipeHistoryEntry>[
      ...state.undoStack,
      SwipeHistoryEntry(item: item, action: SwipeActionType.keep),
    ];
    final nextCombo = _registerDecision();

    state = state.copyWith(
      deck: nextDeck,
      undoStack: nextUndo,
      reviewedIds: Set<String>.unmodifiable(_reviewedIds),
      currentCombo: nextCombo,
      lastFeedback: _nextFeedback('Vaulted', isPositive: true),
    );
    _syncShowdownSelection();

    final analysis = item.analysis;
    if (analysis != null &&
        AdaptiveLearner.shouldRecordKeepAsRescue(
          fromAutopilotRescue: false,
          cullScore: analysis.cullScore,
        )) {
      unawaited(_recordAdaptiveFeedback(item, isRescue: true));
    }

    await _enqueueDb(
      () => _store.markMedia(item.id, ReviewStatus.kept, item.sizeBytes),
    );
    unawaited(loadMoreIfNeeded());
    unawaited(enrichUpcomingTier2());
    return item;
  }

  void setSortMode(DeckSortMode mode) {
    if (state.sortMode == mode) {
      return;
    }
    state = state.copyWith(
      sortMode: mode,
      deck: _sortDeck(_sanitizeDeck(state.deck), mode),
    );
    unawaited(enrichUpcomingTier2());
  }

  void toggleSortMode() {
    final next = state.sortMode == DeckSortMode.smartPurge
        ? DeckSortMode.newestFirst
        : DeckSortMode.smartPurge;
    setSortMode(next);
  }

  Future<void> setSmartMlBoost(bool enabled) async {
    if (!enabled) {
      _tier2Generation += 1;
      _tier2InFlight = null;
    }
    state = state.copyWith(smartMlBoostEnabled: enabled);
    await _enqueueDb(
      () => _store.setPreference(
        ReviewDatabase.prefSmartMlBoost,
        enabled ? 'true' : 'false',
      ),
    );
    if (enabled) {
      unawaited(enrichUpcomingTier2());
    }
  }

  Future<void> setNeuralEmbeddingsEnabled(bool enabled) async {
    state = state.copyWith(
      neuralEmbeddingsEnabled: enabled,
      isNeuralScanPaused: false,
    );
    await _enqueueDb(
      () => _store.setPreference(
        ReviewDatabase.prefNeuralEmbeddings,
        enabled ? 'true' : 'false',
      ),
    );
    if (!enabled) {
      _indexer.cancelNeural();
      state = state.copyWith(neuralIndexingProgress: IndexingProgress.idle);
    } else {
      _startNeuralIndexing(state.deck, _loadGeneration);
    }
  }

  Future<void> resetLearnedPreferences() async {
    state = state.copyWith(
      preferenceWeights: const <String, PreferenceWeight>{},
    );
    await _enqueueDb(_store.clearPreferenceWeights);
  }

  /// Clears ONLY media_analysis and re-indexes the current album without touching reviewed history.
  Future<void> reindexGalleryAnalysis() async {
    _tier2Generation += 1;
    _tier2InFlight = null;
    _indexer.cancel();
    await _enqueueDb(_store.clearMediaAnalysis);

    final clearedDeck = _sanitizeDeck(state.deck)
        .map((item) => item.copyWith(clearAnalysis: true))
        .toList();
    state = state.copyWith(
      deck: _sortDeck(clearedDeck, state.sortMode),
      indexedPhotoCount: 0,
      indexingProgress: IndexingProgress.idle,
      neuralIndexingProgress: IndexingProgress.idle,
    );

    _startBackgroundIndexing(state.deck, _loadGeneration);
  }

  /// Safely stages all high-confidence junk (cullScore >= 80) into the Trash Tray.
  /// NEVER triggers OS deletion directly.
  List<MediaItem> quickSweepStageJunk() {
    final junkItems = state.highConfidenceJunkItems;
    if (junkItems.isEmpty) {
      return const <MediaItem>[];
    }
    final junkIds = junkItems.map((item) => item.id).toSet();
    final nextDeck = _sanitizeDeck(state.deck, extraExcluded: junkIds);
    final nextTray = _sortedNewestFirst(<MediaItem>[
      ...state.trashTray.where((existing) => !junkIds.contains(existing.id)),
      ...junkItems,
    ]);
    final addedUndoEntries = junkItems.reversed.map(
      (item) => SwipeHistoryEntry(item: item, action: SwipeActionType.trash),
    );
    final sweptBytes = junkItems.fold<int>(0, (s, i) => s + i.sizeBytes);
    final nextCombo = _registerDecision(count: junkItems.length);

    state = state.copyWith(
      deck: nextDeck,
      trashTray: nextTray,
      undoStack: <SwipeHistoryEntry>[...state.undoStack, ...addedUndoEntries],
      currentCombo: nextCombo,
      lastFeedback: _nextFeedback(
        '+${ByteFormatter.format(sweptBytes)}',
        isPositive: false,
      ),
    );
    _syncShowdownSelection();
    unawaited(loadMoreIfNeeded());
    unawaited(enrichUpcomingTier2());
    return junkItems;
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
      final dbReviewed = await _store.getReviewedMediaIds();
      _reviewedIds.addAll(dbReviewed);
      final excludedIds = <String>{
        ..._reviewedIds,
        ..._stagedTrashIds(),
        ...state.deck.map((item) => item.id),
      };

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

      final cachedAnalyses = await _store.getAnalysesForIds(
        appended.map((item) => item.id),
      );
      if (generation != _loadGeneration) {
        return;
      }

      final hydrated = appended.map((item) {
        final analysis = cachedAnalyses[item.id];
        if (analysis != null && analysis.modifiedAt == item.modifiedAtMs) {
          return item.copyWith(analysis: analysis);
        }
        return item;
      }).toList();

      final combined = _sanitizeDeck(<MediaItem>[...state.deck, ...hydrated]);
      final nextDeck = combined.length > 1
          ? <MediaItem>[
              combined.first,
              ..._sortDeck(combined.sublist(1), state.sortMode),
            ]
          : combined;

      state = state.copyWith(
        deck: nextDeck,
        reviewedIds: Set<String>.unmodifiable(_reviewedIds),
        hasMorePages: hasMore,
        isLoadingMore: false,
      );

      _syncShowdownSelection();
      _startBackgroundIndexing(nextDeck, generation);
      unawaited(enrichUpcomingTier2());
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
    return stageItem(state.deck.first);
  }

  /// Marks the top photo as kept in SQLite and advances the deck.
  Future<MediaItem?> swipeRight() async {
    if (state.deck.isEmpty) {
      return null;
    }
    return keepItem(state.deck.first);
  }

  /// Moves the top photo to the end of the current session without writing to SQLite.
  MediaItem? swipeUp() {
    if (state.deck.isEmpty) {
      return null;
    }
    final item = state.deck.first;
    final nextDeck = _sanitizeDeck(<MediaItem>[...state.deck.sublist(1), item]);
    final nextUndo = <SwipeHistoryEntry>[
      ...state.undoStack,
      SwipeHistoryEntry(item: item, action: SwipeActionType.skip),
    ];

    state = state.copyWith(
      deck: nextDeck,
      undoStack: nextUndo,
    );
    unawaited(enrichUpcomingTier2());
    return item;
  }

  /// Reverts the last action (supports multi-step undo across trash, keep, skip, and all modes).
  Future<SwipeHistoryEntry?> undo() async {
    if (state.undoStack.isEmpty) {
      return null;
    }
    final entry = state.undoStack.last;
    final nextUndo = state.undoStack.sublist(0, state.undoStack.length - 1);

    switch (entry.action) {
      case SwipeActionType.trash:
        final nextTray = state.trashTray
            .where((existing) => existing.id != entry.item.id)
            .toList();
        var nextBossDamage = state.bossDamageBytes;
        if (entry.fromBossFight && _bossDamagedIds.remove(entry.item.id)) {
          nextBossDamage = math.max(0, nextBossDamage - entry.item.sizeBytes);
        }
        final filteredDeck = _sanitizeDeck(
          state.deck.where((existing) => existing.id != entry.item.id),
        );
        state = state.copyWith(
          deck: <MediaItem>[entry.item, ...filteredDeck],
          trashTray: nextTray,
          undoStack: nextUndo,
          bossDamageBytes: nextBossDamage,
        );
      case SwipeActionType.keep:
        _reviewedIds.remove(entry.item.id);
        final filteredDeck = _sanitizeDeck(
          state.deck.where((existing) => existing.id != entry.item.id),
        );
        state = state.copyWith(
          deck: <MediaItem>[entry.item, ...filteredDeck],
          undoStack: nextUndo,
          reviewedIds: Set<String>.unmodifiable(_reviewedIds),
        );
        await _enqueueDb(() => _store.deleteReviewedMedia(entry.item.id));
      case SwipeActionType.skip:
        final filteredDeck = _sanitizeDeck(
          state.deck.where((existing) => existing.id != entry.item.id),
        );
        state = state.copyWith(
          deck: <MediaItem>[entry.item, ...filteredDeck],
          undoStack: nextUndo,
        );
    }

    _syncShowdownSelection();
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
    var nextBossDamage = state.bossDamageBytes;
    if (_bossDamagedIds.remove(item.id)) {
      nextBossDamage = math.max(0, nextBossDamage - item.sizeBytes);
    }
    final filteredDeck = _sanitizeDeck(
      state.deck.where((entry) => entry.id != item.id),
    );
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
      bossDamageBytes: nextBossDamage,
    );
    _syncShowdownSelection();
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
    _reviewedIds.addAll(confirmedIdSet);

    final remainingItems = state.trashTray
        .where((item) => !confirmedIdSet.contains(item.id))
        .toList();
    final freedBytes = trashedItems.fold<int>(
      0,
      (sum, item) => sum + item.sizeBytes,
    );

    final commitData = await _enqueueDb<(LifetimeStats, ProgressionStats)>(
      () async {
        await _store.markMediaBatch(trashedItems, ReviewStatus.trashed);
        await _store.recordCleanup(
          deletedCount: trashedItems.length,
          freedBytes: freedBytes,
        );
        final stats = await _store.getLifetimeStats();
        final progression = await _store.recordCleanupStreak();
        return (stats, progression);
      },
    );

    final updatedStats = commitData.$1;
    final updatedProgression = commitData.$2;
    final nextUndo = state.undoStack
        .where((entry) => !confirmedIdSet.contains(entry.item.id))
        .toList();

    final summary = SessionSummary(
      clearedCount: trashedItems.length,
      freedBytes: freedBytes,
      lifetimeStats: updatedStats,
      remainingInTray: remainingItems.length,
      progression: updatedProgression,
    );

    final decrementedAlbums = state.albums.map((album) {
      final matching = trashedItems
          .where((item) => album.isAll || item.albumId == album.id)
          .length;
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
      deck: _sanitizeDeck(state.deck),
      trashTray: remainingItems,
      undoStack: nextUndo,
      reviewedIds: Set<String>.unmodifiable(_reviewedIds),
      lifetimeStats: updatedStats,
      progression: updatedProgression,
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
    _reviewedIds.clear();
    state = state.copyWith(reviewedIds: const <String>{});
    await _enqueueDb(_store.resetReviewedHistory);
    final album = state.selectedAlbum;
    if (album != null) {
      await selectAlbum(album);
    } else {
      state = state.copyWith(undoStack: const <SwipeHistoryEntry>[]);
    }
  }

  static List<MediaItem> _sortDeck(
    List<MediaItem> items,
    DeckSortMode mode,
  ) {
    final copy = List<MediaItem>.of(items);
    if (mode == DeckSortMode.newestFirst) {
      copy.sort(_compareNewestFirst);
      return copy;
    }

    copy.sort((a, b) {
      final scoreA = a.analysis?.cullScore ?? 50;
      final scoreB = b.analysis?.cullScore ?? 50;
      final scoreCompare = scoreB.compareTo(scoreA);
      if (scoreCompare != 0) {
        return scoreCompare;
      }
      return _compareNewestFirst(a, b);
    });
    return copy;
  }

  static List<MediaItem> _sortedNewestFirst(List<MediaItem> items) {
    final copy = List<MediaItem>.of(items)..sort(_compareNewestFirst);
    return copy;
  }

  static int _compareNewestFirst(MediaItem a, MediaItem b) {
    final dateCompare = b.createdAt.compareTo(a.createdAt);
    if (dateCompare != 0) {
      return dateCompare;
    }
    return b.id.compareTo(a.id);
  }
}

extension on AnalysisResult {
  Tier2Signals toTier2Signals() {
    return Tier2Signals(
      faceCount: faceCount,
      eyesOpenProb: eyesOpenProb,
      smileProb: smileProb,
      ocrCategory: ocrCategory,
      sceneLabels: sceneLabels,
    );
  }
}
