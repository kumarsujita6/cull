import 'dart:async';

import '../../data/models/media_item.dart';
import '../../data/repositories/gallery_repository.dart';
import '../../data/repositories/review_database.dart';
import '../math/burst_clusterer.dart';
import '../math/scoring_engine.dart';
import '../models/analysis_result.dart';
import '../models/tier2_signals.dart';
import 'tier1_isolate_worker.dart';

class IndexingProgress {
  const IndexingProgress({
    required this.completed,
    required this.total,
    required this.isRunning,
  });

  static const IndexingProgress idle = IndexingProgress(
    completed: 0,
    total: 0,
    isRunning: false,
  );

  final int completed;
  final int total;
  final bool isRunning;

  double get fraction => total <= 0 ? 0 : (completed / total).clamp(0.0, 1.0);
}

typedef Tier1BatchRunner = Future<List<Tier1WorkOutput>> Function(
  List<Tier1WorkItem> batch,
);

class GalleryIndexer {
  GalleryIndexer({
    required this._gallery,
    required this._store,
    Tier1BatchRunner? tier1Runner,
    this.batchSize = 25,
    this.yieldDelay = const Duration(milliseconds: 16),
    DateTime Function()? nowProvider,
  }) : _tier1Runner = tier1Runner ?? runTier1BatchInIsolate,
       _nowProvider = nowProvider ?? DateTime.now;

  final GalleryRepository _gallery;
  final ReviewStore _store;
  final Tier1BatchRunner _tier1Runner;
  final int batchSize;
  final Duration yieldDelay;
  final DateTime Function() _nowProvider;

  int _generation = 0;

  void cancel() {
    _generation += 1;
  }

  Future<void> indexItems({
    required List<MediaItem> items,
    required void Function(IndexingProgress progress) onProgress,
    required void Function(Map<String, AnalysisResult> analyses) onBatchUpdated,
  }) async {
    final generation = ++_generation;
    if (items.isEmpty) {
      onProgress(IndexingProgress.idle);
      return;
    }

    final existingById = await _store.getAllAnalyses();
    if (generation != _generation) {
      return;
    }

    final pending = items.where((item) {
      final existing = existingById[item.id];
      return existing == null || existing.modifiedAt != item.modifiedAtMs;
    }).toList();

    if (pending.isEmpty) {
      final clustered = _reclusterAndScore(items, existingById);
      if (clustered.isNotEmpty) {
        await _store.upsertAnalysisBatch(clustered.values.toList());
        if (generation == _generation) {
          onBatchUpdated(clustered);
        }
      }
      onProgress(IndexingProgress.idle);
      return;
    }

    final total = pending.length;
    var completed = 0;
    onProgress(IndexingProgress(completed: 0, total: total, isRunning: true));

    final workingAnalyses = Map<String, AnalysisResult>.of(existingById);

    for (var start = 0; start < pending.length; start += batchSize) {
      if (generation != _generation) {
        return;
      }

      final end = (start + batchSize < pending.length)
          ? start + batchSize
          : pending.length;
      final batchItems = pending.sublist(start, end);

      final workItems = await _fetchThumbnailBatch(batchItems, generation);
      if (generation != _generation) {
        return;
      }

      final outputs = workItems.isEmpty
          ? const <Tier1WorkOutput>[]
          : await _tier1Runner(workItems);
      if (generation != _generation) {
        return;
      }

      final now = _nowProvider();
      final nowMs = now.millisecondsSinceEpoch;
      final itemById = <String, MediaItem>{
        for (final item in batchItems) item.id: item,
      };
      final rawResults = <AnalysisResult>[];

      for (final output in outputs) {
        final metrics = output.metrics;
        final item = itemById[output.mediaId];
        if (metrics == null || item == null) {
          continue;
        }
        final scored = ScoringEngine.evaluate(
          ScoringInput(
            laplacianVar: metrics.laplacianVar,
            meanLuma: metrics.meanLuma,
            stdLuma: metrics.stdLuma,
            isScreenshot: metrics.isScreenshot,
            albumName: item.albumName,
            createdAt: item.createdAt,
            now: now,
          ),
        );
        final result = AnalysisResult(
          mediaId: item.id,
          modifiedAt: item.modifiedAtMs,
          dHash: metrics.dHash,
          laplacianVar: metrics.laplacianVar,
          meanLuma: metrics.meanLuma,
          stdLuma: metrics.stdLuma,
          isHeavyHitter: metrics.isHeavyHitter,
          cullScore: scored.cullScore,
          primaryBadge: scored.primaryBadge,
          tierCompleted: 1,
          analyzedAt: nowMs,
        );
        workingAnalyses[item.id] = result;
        rawResults.add(result);
      }

      if (rawResults.isNotEmpty) {
        await _store.upsertAnalysisBatch(rawResults);
      }

      final updatedClusters = _reclusterAndScore(items, workingAnalyses);
      if (updatedClusters.isNotEmpty) {
        workingAnalyses.addAll(updatedClusters);
        await _store.upsertAnalysisBatch(updatedClusters.values.toList());
        if (generation == _generation) {
          onBatchUpdated(updatedClusters);
        }
      }

      completed += batchItems.length;
      if (generation == _generation) {
        onProgress(
          IndexingProgress(
            completed: completed,
            total: total,
            isRunning: completed < total,
          ),
        );
      }

      if (end < pending.length && yieldDelay > Duration.zero) {
        await Future<void>.delayed(yieldDelay);
      }
    }

    if (generation == _generation) {
      onProgress(
        IndexingProgress(completed: total, total: total, isRunning: false),
      );
    }
  }

  Future<List<Tier1WorkItem>> _fetchThumbnailBatch(
    List<MediaItem> batchItems,
    int generation,
  ) async {
    final workItems = <Tier1WorkItem>[];
    const fetchChunk = 6;

    for (var start = 0; start < batchItems.length; start += fetchChunk) {
      if (generation != _generation) {
        return const <Tier1WorkItem>[];
      }
      final end = (start + fetchChunk < batchItems.length)
          ? start + fetchChunk
          : batchItems.length;
      final chunk = batchItems.sublist(start, end);
      final fetched = await Future.wait(
        chunk.map((item) async {
          try {
            final bytes = await _gallery.getThumbnailBytes(
              item.id,
              width: 256,
              height: 256,
            );
            if (bytes == null || bytes.isEmpty) {
              return null;
            }
            return Tier1WorkItem(
              mediaId: item.id,
              thumbnailBytes: bytes,
              sizeBytes: item.sizeBytes,
              isVideo: item.isVideo,
              albumName: item.albumName,
            );
          } catch (_) {
            return null;
          }
        }),
      );
      for (final item in fetched) {
        if (item != null) {
          workItems.add(item);
        }
      }
    }
    return workItems;
  }

  Map<String, AnalysisResult> _reclusterAndScore(
    List<MediaItem> items,
    Map<String, AnalysisResult> analysesById,
  ) {
    final candidates = <ClusterCandidate>[];
    final itemById = <String, MediaItem>{};

    for (final item in items) {
      final analysis = analysesById[item.id];
      if (analysis == null) {
        continue;
      }
      itemById[item.id] = item;
      candidates.add(
        ClusterCandidate(
          id: item.id,
          dHash: analysis.dHash,
          createdAtMs: item.createdAt.millisecondsSinceEpoch,
          width: item.width,
          height: item.height,
          laplacianVar: analysis.laplacianVar,
          eyesOpenProb: analysis.eyesOpenProb,
          smileProb: analysis.smileProb,
        ),
      );
    }

    if (candidates.isEmpty) {
      return const <String, AnalysisResult>{};
    }

    final assignments = BurstClusterer.cluster(candidates);
    final now = _nowProvider();
    final updated = <String, AnalysisResult>{};

    for (final entry in assignments.entries) {
      final id = entry.key;
      final assignment = entry.value;
      final item = itemById[id]!;
      final existing = analysesById[id]!;
      final isScreenshot = ScoringEngine.isScreenshotAlbum(item.albumName);

      final scored = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: existing.laplacianVar,
          meanLuma: existing.meanLuma,
          stdLuma: existing.stdLuma,
          isScreenshot: isScreenshot,
          albumName: item.albumName,
          createdAt: item.createdAt,
          now: now,
          inBurst: assignment.burstGroupId != null,
          isBurstBest: assignment.isBurstBest,
          isDuplicate: assignment.isDuplicate,
          faceCount: existing.faceCount,
          eyesOpenProb: existing.eyesOpenProb,
          smileProb: existing.smileProb,
          ocrCategory: existing.ocrCategory,
        ),
      );

      final merged = existing.copyWith(
        burstGroupId: assignment.burstGroupId,
        clearBurstGroupId: assignment.burstGroupId == null,
        isBurstBest: assignment.isBurstBest,
        isDuplicate: assignment.isDuplicate,
        duplicateGroupId: assignment.duplicateGroupId,
        clearDuplicateGroupId: assignment.duplicateGroupId == null,
        duplicateCopyIndex: assignment.duplicateCopyIndex,
        duplicateCopyCount: assignment.duplicateCopyCount,
        cullScore: scored.cullScore,
        primaryBadge: scored.primaryBadge,
      );

      if (merged != existing) {
        updated[id] = merged;
      }
    }

    return updated;
  }

  /// Helper to rescore an existing Tier 1 result after Tier 2 signals arrive.
  static AnalysisResult mergeTier2Signals({
    required MediaItem item,
    required AnalysisResult existing,
    required Tier2Signals signals,
    required DateTime now,
  }) {
    final isScreenshot = ScoringEngine.isScreenshotAlbum(item.albumName);
    final scored = ScoringEngine.evaluate(
      ScoringInput(
        laplacianVar: existing.laplacianVar,
        meanLuma: existing.meanLuma,
        stdLuma: existing.stdLuma,
        isScreenshot: isScreenshot,
        albumName: item.albumName,
        createdAt: item.createdAt,
        now: now,
        inBurst: existing.burstGroupId != null,
        isBurstBest: existing.isBurstBest,
        isDuplicate: existing.isDuplicate,
        faceCount: signals.faceCount,
        eyesOpenProb: signals.eyesOpenProb,
        smileProb: signals.smileProb,
        ocrCategory: signals.ocrCategory,
      ),
    );
    return existing.copyWith(
      faceCount: signals.faceCount,
      eyesOpenProb: signals.eyesOpenProb,
      clearEyesOpenProb: signals.eyesOpenProb == null,
      smileProb: signals.smileProb,
      clearSmileProb: signals.smileProb == null,
      ocrCategory: signals.ocrCategory,
      cullScore: scored.cullScore,
      primaryBadge: scored.primaryBadge,
      tierCompleted: 2,
      analyzedAt: now.millisecondsSinceEpoch,
    );
  }
}
