import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cull/data/models/image_tier.dart';
import 'package:cull/data/models/media_item.dart';
import 'package:cull/data/models/review_status.dart';
import 'package:cull/data/models/session_summary.dart';
import 'package:cull/data/repositories/gallery_repository.dart';
import 'package:cull/data/repositories/review_database.dart';
import 'package:cull/intelligence/models/analysis_result.dart';
import 'package:cull/intelligence/models/preference_weight.dart';
import 'package:cull/intelligence/models/tier2_signals.dart';
import 'package:cull/intelligence/workers/embedding_provider.dart';
import 'package:cull/intelligence/workers/gallery_indexer.dart';
import 'package:cull/intelligence/workers/ml_signal_provider.dart';
import 'package:cull/intelligence/workers/tier1_isolate_worker.dart';

/// Valid 1x1 transparent PNG so Image.memory decodes cleanly in widget tests.
final Uint8List kTestPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class FakeGalleryRepository implements GalleryRepository {
  FakeGalleryRepository({
    this.permissionStatus = GalleryPermissionStatus.granted,
    List<MediaAlbum>? albums,
    Map<String, List<MediaItem>>? mediaByAlbum,
  }) : albums = albums ?? const <MediaAlbum>[],
       mediaByAlbum = mediaByAlbum ?? <String, List<MediaItem>>{};

  GalleryPermissionStatus permissionStatus;
  List<MediaAlbum> albums;
  Map<String, List<MediaItem>> mediaByAlbum;

  Future<List<String>> Function(List<MediaItem> items)? onMoveToTrash;
  int moveToTrashCallCount = 0;
  List<MediaItem> lastTrashRequest = const <MediaItem>[];
  final List<(String, ImageTier)> tieredRequests = <(String, ImageTier)>[];

  @override
  Future<GalleryPermissionStatus> getPermissionStatus() async =>
      permissionStatus;

  @override
  Future<GalleryPermissionStatus> requestPermission() async => permissionStatus;

  @override
  Future<void> openAppSettings() async {}

  @override
  Future<void> presentLimitedPicker() async {}

  @override
  Future<List<MediaAlbum>> getAlbums() async => albums;

  @override
  Future<List<MediaItem>> getMediaInAlbum(
    String albumId, {
    int page = 0,
    int pageSize = 60,
  }) async {
    final all = mediaByAlbum[albumId] ?? const <MediaItem>[];
    final start = page * pageSize;
    if (start >= all.length) {
      return const <MediaItem>[];
    }
    final end = (start + pageSize < all.length) ? start + pageSize : all.length;
    return all.sublist(start, end);
  }

  @override
  Future<Uint8List?> getThumbnailBytes(
    String mediaId, {
    int width = 900,
    int height = 1200,
    int quality = 85,
  }) async => kTestPngBytes;

  @override
  Future<Uint8List?> getTieredImageBytes(
    String mediaId, {
    required ImageTier tier,
    int originalWidth = 0,
    int originalHeight = 0,
  }) async {
    tieredRequests.add((mediaId, tier));
    return kTestPngBytes;
  }

  @override
  Future<File?> getMediaFile(String mediaId) async => null;

  @override
  Future<List<String>> moveToTrash(List<MediaItem> items) async {
    moveToTrashCallCount += 1;
    lastTrashRequest = List<MediaItem>.of(items);
    final handler = onMoveToTrash;
    if (handler != null) {
      return handler(items);
    }
    return items.map((item) => item.id).toList();
  }
}

class FakeReviewStore implements ReviewStore {
  final Map<String, ReviewStatus> reviewed = <String, ReviewStatus>{};
  final List<CleanupHistoryEntry> cleanupHistory = <CleanupHistoryEntry>[];
  final Map<String, AnalysisResult> analyses = <String, AnalysisResult>{};
  final Map<String, String> preferences = <String, String>{};
  final Map<String, PreferenceWeight> preferenceWeights =
      <String, PreferenceWeight>{};
  ProgressionStats progression = ProgressionStats.empty;

  @override
  Future<Set<String>> getKeptMediaIds() async {
    return reviewed.entries
        .where((entry) => entry.value == ReviewStatus.kept)
        .map((entry) => entry.key)
        .toSet();
  }

  @override
  Future<Set<String>> getReviewedMediaIds() async => reviewed.keys.toSet();

  @override
  Future<void> markMedia(
    String mediaId,
    ReviewStatus status,
    int sizeBytes, {
    DateTime? reviewedAt,
  }) async {
    reviewed[mediaId] = status;
  }

  @override
  Future<void> markMediaBatch(
    List<MediaItem> items,
    ReviewStatus status, {
    DateTime? reviewedAt,
  }) async {
    for (final item in items) {
      reviewed[item.id] = status;
    }
  }

  @override
  Future<void> deleteReviewedMedia(String mediaId) async {
    reviewed.remove(mediaId);
  }

  @override
  Future<void> recordCleanup({
    required int deletedCount,
    required int freedBytes,
    DateTime? completedAt,
  }) async {
    cleanupHistory.add(
      CleanupHistoryEntry(
        deletedCount: deletedCount,
        freedBytes: freedBytes,
        completedAt: completedAt ?? DateTime.now(),
      ),
    );
  }

  @override
  Future<LifetimeStats> getLifetimeStats() async {
    var cleared = 0;
    var freed = 0;
    for (final entry in cleanupHistory) {
      cleared += entry.deletedCount;
      freed += entry.freedBytes;
    }
    return LifetimeStats(totalCleared: cleared, totalFreedBytes: freed);
  }

  @override
  Future<void> resetReviewedHistory() async {
    reviewed.clear();
  }

  @override
  Future<Map<String, AnalysisResult>> getAllAnalyses() async =>
      Map<String, AnalysisResult>.of(analyses);

  @override
  Future<Map<String, AnalysisResult>> getAnalysesForIds(
    Iterable<String> mediaIds,
  ) async {
    final out = <String, AnalysisResult>{};
    for (final id in mediaIds) {
      final result = analyses[id];
      if (result != null) {
        out[id] = result;
      }
    }
    return out;
  }

  @override
  Future<void> upsertAnalysisBatch(List<AnalysisResult> results) async {
    for (final result in results) {
      analyses[result.mediaId] = result;
    }
  }

  @override
  Future<int> getIndexedAnalysisCount() async => analyses.length;

  @override
  Future<void> clearMediaAnalysis() async {
    analyses.clear();
  }

  @override
  Future<String?> getPreference(String key) async => preferences[key];

  @override
  Future<void> setPreference(String key, String value) async {
    preferences[key] = value;
  }

  @override
  Future<ProgressionStats> getProgressionStats() async => progression;

  @override
  Future<ProgressionStats> recordCleanupStreak({DateTime? completedAt}) async {
    final now = completedAt ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final key =
        '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    var nextStreak = 1;
    final last = progression.lastCleanupDate;
    if (last != null) {
      final parsed = DateTime.tryParse(last);
      if (parsed != null) {
        final diff = today
            .difference(DateTime(parsed.year, parsed.month, parsed.day))
            .inDays;
        if (diff <= 0) {
          nextStreak = progression.dailyStreak <= 0
              ? 1
              : progression.dailyStreak;
        } else if (diff == 1) {
          nextStreak = progression.dailyStreak + 1;
        }
      }
    }
    progression = progression.copyWith(
      dailyStreak: nextStreak,
      lastCleanupDate: key,
    );
    return progression;
  }

  @override
  Future<void> updateBestCombo(int combo) async {
    if (combo > progression.bestCombo) {
      progression = progression.copyWith(bestCombo: combo);
    }
  }

  @override
  Future<Map<String, PreferenceWeight>> getAllPreferenceWeights() async =>
      Map<String, PreferenceWeight>.of(preferenceWeights);

  @override
  Future<void> upsertPreferenceWeights(List<PreferenceWeight> weights) async {
    for (final entry in weights) {
      preferenceWeights[entry.featureKey] = entry;
    }
  }

  @override
  Future<void> clearPreferenceWeights() async {
    preferenceWeights.clear();
  }
}

class FakeMlSignalProvider implements MlSignalProvider {
  FakeMlSignalProvider({
    this.signalsById = const <String, Tier2Signals>{},
  });

  final Map<String, Tier2Signals> signalsById;
  int callCount = 0;
  final List<String> analyzedIds = <String>[];
  bool disposed = false;

  @override
  Future<Tier2Signals> analyze(
    MediaItem item, {
    required double stdLuma,
  }) async {
    callCount += 1;
    analyzedIds.add(item.id);
    return signalsById[item.id] ?? Tier2Signals.empty;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class FakeEmbeddingProvider implements EmbeddingProvider {
  FakeEmbeddingProvider({
    this.status = EmbeddingEngineStatus.liteFallback,
    this.vector,
  });

  final EmbeddingEngineStatus status;
  final Int8List? vector;
  bool disposed = false;
  int callCount = 0;

  @override
  EmbeddingEngineStatus get engineStatus => status;

  @override
  Future<void> initialize() async {}

  @override
  Future<Int8List?> embed(Uint8List thumbnailBytes) async {
    callCount += 1;
    return vector;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

GalleryIndexer createNoopIndexer({
  required GalleryRepository gallery,
  required ReviewStore store,
  EmbeddingProvider? embeddingProvider,
}) {
  return GalleryIndexer(
    gallery: gallery,
    store: store,
    embeddingProvider: embeddingProvider,
    yieldDelay: Duration.zero,
    neuralYieldDelay: Duration.zero,
    tier1Runner: (batch) async => batch
        .map(
          (item) => Tier1WorkOutput(mediaId: item.mediaId, metrics: null),
        )
        .toList(),
  );
}
