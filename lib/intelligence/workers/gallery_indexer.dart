import 'dart:async';
import 'dart:typed_data';

import '../../data/models/image_tier.dart';
import '../../data/models/media_item.dart';
import '../../data/repositories/gallery_repository.dart';
import '../../data/repositories/review_database.dart';
import '../math/adaptive_learner.dart';
import '../math/autopilot_bucketer.dart';
import '../math/burst_clusterer.dart';
import '../math/meme_detector.dart';
import '../math/scoring_engine.dart';
import '../math/semantic_clusterer.dart';
import '../models/analysis_result.dart';
import '../models/cull_badge.dart';
import '../models/preference_weight.dart';
import '../models/tier2_signals.dart';
import 'embedding_provider.dart';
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
    this._embeddingProvider,
    Tier1BatchRunner? tier1Runner,
    this.batchSize = 25,
    this.neuralBatchSize = 10,
    this.yieldDelay = const Duration(milliseconds: 16),
    this.neuralYieldDelay = const Duration(milliseconds: 24),
    DateTime Function()? nowProvider,
  }) : _tier1Runner = tier1Runner ?? runTier1BatchInIsolate,
       _nowProvider = nowProvider ?? DateTime.now;

  final GalleryRepository _gallery;
  final ReviewStore _store;
  final EmbeddingProvider? _embeddingProvider;
  final Tier1BatchRunner _tier1Runner;
  final int batchSize;
  final int neuralBatchSize;
  final Duration yieldDelay;
  final Duration neuralYieldDelay;
  final DateTime Function() _nowProvider;

  int _generation = 0;
  int _neuralGeneration = 0;

  void cancel() {
    _generation += 1;
    _neuralGeneration += 1;
  }

  void cancelNeural() {
    _neuralGeneration += 1;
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

    final results = await Future.wait<Object>(<Future<Object>>[
      _store.getAllAnalyses(),
      _store.getAllPreferenceWeights(),
    ]);
    if (generation != _generation) {
      return;
    }
    final existingById = results[0] as Map<String, AnalysisResult>;
    final preferenceWeights = results[1] as Map<String, PreferenceWeight>;

    final pending = items.where((item) {
      final existing = existingById[item.id];
      return existing == null || existing.modifiedAt != item.modifiedAtMs;
    }).toList();

    if (pending.isEmpty) {
      final clustered = _reclusterAndScore(
        items,
        existingById,
        preferenceWeights,
      );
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
        final scored = evaluateWithAdaptiveDelta(
          item: item,
          laplacianVar: metrics.laplacianVar,
          meanLuma: metrics.meanLuma,
          stdLuma: metrics.stdLuma,
          isScreenshot: metrics.isScreenshot,
          now: now,
          preferenceWeights: preferenceWeights,
        );
        final preliminary = AnalysisResult(
          mediaId: item.id,
          modifiedAt: item.modifiedAtMs,
          dHash: metrics.dHash,
          laplacianVar: metrics.laplacianVar,
          meanLuma: metrics.meanLuma,
          stdLuma: metrics.stdLuma,
          isHeavyHitter: metrics.isHeavyHitter,
          cullScore: scored.cullScore,
          primaryBadge: scored.primaryBadge,
          personalDelta: scored.personalDelta,
          tierCompleted: 1,
          analyzedAt: nowMs,
        );
        final zone = AutopilotBucketer.classifyZone(
          analysis: preliminary,
          createdAt: item.createdAt,
          now: now,
        );
        final result = preliminary.copyWith(aiZone: zone);
        workingAnalyses[item.id] = result;
        rawResults.add(result);
      }

      if (rawResults.isNotEmpty) {
        await _store.upsertAnalysisBatch(rawResults);
      }

      final updatedClusters = _reclusterAndScore(
        items,
        workingAnalyses,
        preferenceWeights,
      );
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

  /// Throttled background neural embedding & cross-angle lookalike clustering.
  ///
  /// Processes 10 thumbnails per batch with a 24ms thermal/battery yield delay,
  /// caching quantized `Int8List` vectors permanently in SQLite so each photo
  /// is embedded ONCE.
  Future<void> indexNeuralEmbeddings({
    required List<MediaItem> items,
    required void Function(IndexingProgress progress) onProgress,
    required void Function(Map<String, AnalysisResult> analyses) onBatchUpdated,
    bool Function()? isPaused,
  }) async {
    final provider = _embeddingProvider;
    if (provider == null || items.isEmpty) {
      onProgress(IndexingProgress.idle);
      return;
    }

    final generation = ++_neuralGeneration;
    final results = await Future.wait<Object>(<Future<Object>>[
      _store.getAllAnalyses(),
      _store.getAllPreferenceWeights(),
    ]);
    if (generation != _neuralGeneration) {
      return;
    }

    final workingAnalyses = Map<String, AnalysisResult>.of(
      results[0] as Map<String, AnalysisResult>,
    );
    final preferenceWeights = results[1] as Map<String, PreferenceWeight>;

    final pending = items.where((item) {
      if (item.isVideo) {
        return false;
      }
      final existing = workingAnalyses[item.id] ?? item.analysis;
      if (existing == null) {
        return false;
      }
      return existing.embeddingVec == null || existing.embeddingVec!.isEmpty;
    }).toList();

    if (pending.isEmpty) {
      final reclustered = _reclusterAndScore(
        items,
        workingAnalyses,
        preferenceWeights,
      );
      if (reclustered.isNotEmpty) {
        await _store.upsertAnalysisBatch(reclustered.values.toList());
        if (generation == _neuralGeneration) {
          onBatchUpdated(reclustered);
        }
      }
      onProgress(IndexingProgress.idle);
      return;
    }

    final total = pending.length;
    var completed = 0;
    onProgress(IndexingProgress(completed: 0, total: total, isRunning: true));

    for (var start = 0; start < pending.length; start += neuralBatchSize) {
      if (generation != _neuralGeneration) {
        return;
      }
      if (isPaused != null && isPaused()) {
        onProgress(
          IndexingProgress(
            completed: completed,
            total: total,
            isRunning: false,
          ),
        );
        return;
      }

      final end = (start + neuralBatchSize < pending.length)
          ? start + neuralBatchSize
          : pending.length;
      final batchItems = pending.sublist(start, end);
      final updatedBatch = <AnalysisResult>[];

      for (final item in batchItems) {
        if (generation != _neuralGeneration) {
          return;
        }
        if (isPaused != null && isPaused()) {
          if (updatedBatch.isNotEmpty) {
            await _store.upsertAnalysisBatch(updatedBatch);
            final clustered = _reclusterAndScore(
              items,
              workingAnalyses,
              preferenceWeights,
            );
            if (clustered.isNotEmpty) {
              workingAnalyses.addAll(clustered);
              await _store.upsertAnalysisBatch(clustered.values.toList());
              onBatchUpdated(clustered);
            }
          }
          onProgress(
            IndexingProgress(
              completed: completed,
              total: total,
              isRunning: false,
            ),
          );
          return;
        }

        final existing = workingAnalyses[item.id] ?? item.analysis;
        if (existing == null) {
          completed += 1;
          continue;
        }

        Uint8List? bytes;
        try {
          bytes = await _gallery.getTieredImageBytes(
            item.id,
            tier: ImageTier.micro,
            originalWidth: item.width,
            originalHeight: item.height,
          );
        } catch (_) {
          bytes = null;
        }

        if (bytes != null && bytes.isNotEmpty) {
          final vector = await provider.embed(bytes);
          if (generation != _neuralGeneration) {
            return;
          }
          if (vector != null && vector.isNotEmpty) {
            final withVec = existing.copyWith(embeddingVec: vector);
            workingAnalyses[item.id] = withVec;
            updatedBatch.add(withVec);
          }
        }
        completed += 1;
      }

      if (updatedBatch.isNotEmpty) {
        await _store.upsertAnalysisBatch(updatedBatch);
        final clustered = _reclusterAndScore(
          items,
          workingAnalyses,
          preferenceWeights,
        );
        if (clustered.isNotEmpty) {
          workingAnalyses.addAll(clustered);
          await _store.upsertAnalysisBatch(clustered.values.toList());
          if (generation == _neuralGeneration) {
            onBatchUpdated(clustered);
          }
        } else if (generation == _neuralGeneration) {
          onBatchUpdated(<String, AnalysisResult>{
            for (final result in updatedBatch) result.mediaId: result,
          });
        }
      }

      if (generation == _neuralGeneration) {
        onProgress(
          IndexingProgress(
            completed: completed,
            total: total,
            isRunning: completed < total,
          ),
        );
      }

      if (end < pending.length && neuralYieldDelay > Duration.zero) {
        await Future<void>.delayed(neuralYieldDelay);
      }
    }

    if (generation == _neuralGeneration) {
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
            final bytes = await _gallery.getTieredImageBytes(
              item.id,
              tier: ImageTier.micro,
              originalWidth: item.width,
              originalHeight: item.height,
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
    Map<String, PreferenceWeight> preferenceWeights,
  ) {
    final burstCandidates = <ClusterCandidate>[];
    final itemById = <String, MediaItem>{};

    for (final item in items) {
      final analysis = analysesById[item.id];
      if (analysis == null) {
        continue;
      }
      itemById[item.id] = item;
      burstCandidates.add(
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

    if (burstCandidates.isEmpty) {
      return const <String, AnalysisResult>{};
    }

    final burstAssignments = BurstClusterer.cluster(burstCandidates);

    // Run cross-angle semantic lookalike clustering on embedded items.
    final semanticCandidates = <SemanticCandidate>[];
    for (final entry in itemById.entries) {
      final id = entry.key;
      final item = entry.value;
      final analysis = analysesById[id]!;
      final vec = analysis.embeddingVec;
      if (vec == null || vec.isEmpty) {
        continue;
      }
      final burst = burstAssignments[id];
      semanticCandidates.add(
        SemanticCandidate(
          id: id,
          embeddingVec: vec,
          createdAtMs: item.createdAt.millisecondsSinceEpoch,
          width: item.width,
          height: item.height,
          laplacianVar: analysis.laplacianVar,
          meanLuma: analysis.meanLuma,
          stdLuma: analysis.stdLuma,
          eyesOpenProb: analysis.eyesOpenProb,
          smileProb: analysis.smileProb,
          burstGroupId: burst?.burstGroupId,
          duplicateGroupId: burst?.duplicateGroupId,
        ),
      );
    }

    final semanticAssignments = semanticCandidates.length >= 2
        ? SemanticClusterer.cluster(semanticCandidates)
        : const <String, SemanticClusterAssignment>{};

    final now = _nowProvider();
    final updated = <String, AnalysisResult>{};

    for (final entry in burstAssignments.entries) {
      final id = entry.key;
      final burst = entry.value;
      final semantic =
          semanticAssignments[id] ?? SemanticClusterAssignment.none;
      final item = itemById[id]!;
      final existing = analysesById[id]!;
      final isScreenshot = ScoringEngine.isScreenshotAlbum(item.albumName);

      final scored = evaluateWithAdaptiveDelta(
        item: item,
        laplacianVar: existing.laplacianVar,
        meanLuma: existing.meanLuma,
        stdLuma: existing.stdLuma,
        isScreenshot: isScreenshot,
        now: now,
        inBurst: burst.burstGroupId != null,
        isBurstBest: burst.isBurstBest,
        isDuplicate: burst.isDuplicate,
        inSemanticCluster: semantic.semanticClusterId != null,
        isSemanticClusterBest: semantic.isClusterBest,
        faceCount: existing.faceCount,
        eyesOpenProb: existing.eyesOpenProb,
        smileProb: existing.smileProb,
        ocrCategory: existing.ocrCategory,
        sceneLabels: existing.sceneLabels,
        memeScore: existing.memeScore,
        preferenceWeights: preferenceWeights,
      );

      final candidate = existing.copyWith(
        burstGroupId: burst.burstGroupId,
        clearBurstGroupId: burst.burstGroupId == null,
        isBurstBest: burst.isBurstBest,
        isDuplicate: burst.isDuplicate,
        duplicateGroupId: burst.duplicateGroupId,
        clearDuplicateGroupId: burst.duplicateGroupId == null,
        duplicateCopyIndex: burst.duplicateCopyIndex,
        duplicateCopyCount: burst.duplicateCopyCount,
        semanticClusterId: semantic.semanticClusterId,
        clearSemanticClusterId: semantic.semanticClusterId == null,
        isClusterBest: semantic.isClusterBest,
        clusterBestMediaId: semantic.clusterBestMediaId,
        clearClusterBestMediaId: semantic.clusterBestMediaId == null,
        cullScore: scored.cullScore,
        primaryBadge: scored.primaryBadge,
        personalDelta: scored.personalDelta,
      );

      final nextZone = AutopilotBucketer.classifyZone(
        analysis: candidate,
        createdAt: item.createdAt,
        now: now,
      );
      final merged = candidate.copyWith(aiZone: nextZone);

      if (merged != existing) {
        updated[id] = merged;
      }
    }

    return updated;
  }

  /// Two-pass scoring helper that resolves the photo's badge first, extracts
  /// adaptive feature keys, applies bounded `personalDelta`, and returns the
  /// final score, badge, and delta.
  static ({int cullScore, CullBadge primaryBadge, int personalDelta})
  evaluateWithAdaptiveDelta({
    required MediaItem item,
    required double laplacianVar,
    required double meanLuma,
    required double stdLuma,
    required bool isScreenshot,
    required DateTime now,
    bool inBurst = false,
    bool isBurstBest = false,
    bool isDuplicate = false,
    bool inSemanticCluster = false,
    bool isSemanticClusterBest = false,
    int faceCount = 0,
    double? eyesOpenProb,
    double? smileProb,
    OcrCategory ocrCategory = OcrCategory.none,
    List<String> sceneLabels = const <String>[],
    double memeScore = 0.0,
    Map<String, PreferenceWeight> preferenceWeights =
        const <String, PreferenceWeight>{},
  }) {
    final firstPass = ScoringEngine.evaluate(
      ScoringInput(
        laplacianVar: laplacianVar,
        meanLuma: meanLuma,
        stdLuma: stdLuma,
        isScreenshot: isScreenshot,
        albumName: item.albumName,
        createdAt: item.createdAt,
        now: now,
        inBurst: inBurst,
        isBurstBest: isBurstBest,
        isDuplicate: isDuplicate,
        inSemanticCluster: inSemanticCluster,
        isSemanticClusterBest: isSemanticClusterBest,
        faceCount: faceCount,
        eyesOpenProb: eyesOpenProb,
        smileProb: smileProb,
        ocrCategory: ocrCategory,
        sceneLabels: sceneLabels,
        memeScore: memeScore,
      ),
    );

    if (preferenceWeights.isEmpty) {
      return (
        cullScore: firstPass.cullScore,
        primaryBadge: firstPass.primaryBadge,
        personalDelta: 0,
      );
    }

    final keys = AdaptiveLearner.extractFeatureKeys(
      sceneLabels: sceneLabels,
      primaryBadge: firstPass.primaryBadge,
      albumName: item.albumName,
    );
    final personalDelta = AdaptiveLearner.computePersonalDelta(
      weightsByKey: preferenceWeights,
      featureKeys: keys,
    );
    final finalPass = ScoringEngine.evaluate(
      ScoringInput(
        laplacianVar: laplacianVar,
        meanLuma: meanLuma,
        stdLuma: stdLuma,
        isScreenshot: isScreenshot,
        albumName: item.albumName,
        createdAt: item.createdAt,
        now: now,
        inBurst: inBurst,
        isBurstBest: isBurstBest,
        isDuplicate: isDuplicate,
        inSemanticCluster: inSemanticCluster,
        isSemanticClusterBest: isSemanticClusterBest,
        faceCount: faceCount,
        eyesOpenProb: eyesOpenProb,
        smileProb: smileProb,
        ocrCategory: ocrCategory,
        sceneLabels: sceneLabels,
        memeScore: memeScore,
        personalDelta: personalDelta,
      ),
    );

    return (
      cullScore: finalPass.cullScore,
      primaryBadge: finalPass.primaryBadge,
      personalDelta: personalDelta,
    );
  }

  /// Helper to rescore an existing Tier 1 result after Tier 2 signals arrive.
  static AnalysisResult mergeTier2Signals({
    required MediaItem item,
    required AnalysisResult existing,
    required Tier2Signals signals,
    required DateTime now,
    Map<String, PreferenceWeight> preferenceWeights =
        const <String, PreferenceWeight>{},
  }) {
    final isScreenshot = ScoringEngine.isScreenshotAlbum(item.albumName);
    final mergedLabels = signals.sceneLabels.isNotEmpty
        ? signals.sceneLabels
        : existing.sceneLabels;
    final computedMemeScore = MemeDetector.score(
      sceneLabels: mergedLabels,
      albumName: item.albumName,
      ocrCategory: signals.ocrCategory,
      ocrText: signals.ocrText,
    );
    final effectiveMemeScore = signals.ocrCategory == OcrCategory.document
        ? 0.0
        : (signals.ocrText.isNotEmpty || signals.sceneLabels.isNotEmpty
              ? computedMemeScore
              : existing.memeScore);

    final scored = evaluateWithAdaptiveDelta(
      item: item,
      laplacianVar: existing.laplacianVar,
      meanLuma: existing.meanLuma,
      stdLuma: existing.stdLuma,
      isScreenshot: isScreenshot,
      now: now,
      inBurst: existing.burstGroupId != null,
      isBurstBest: existing.isBurstBest,
      isDuplicate: existing.isDuplicate,
      inSemanticCluster: existing.semanticClusterId != null,
      isSemanticClusterBest: existing.isClusterBest,
      faceCount: signals.faceCount,
      eyesOpenProb: signals.eyesOpenProb,
      smileProb: signals.smileProb,
      ocrCategory: signals.ocrCategory,
      sceneLabels: mergedLabels,
      memeScore: effectiveMemeScore,
      preferenceWeights: preferenceWeights,
    );

    final updated = existing.copyWith(
      faceCount: signals.faceCount,
      eyesOpenProb: signals.eyesOpenProb,
      clearEyesOpenProb: signals.eyesOpenProb == null,
      smileProb: signals.smileProb,
      clearSmileProb: signals.smileProb == null,
      ocrCategory: signals.ocrCategory,
      sceneLabels: mergedLabels,
      memeScore: effectiveMemeScore,
      cullScore: scored.cullScore,
      primaryBadge: scored.primaryBadge,
      personalDelta: scored.personalDelta,
      tierCompleted: 2,
      analyzedAt: now.millisecondsSinceEpoch,
    );
    final nextZone = AutopilotBucketer.classifyZone(
      analysis: updated,
      createdAt: item.createdAt,
      now: now,
    );
    return updated.copyWith(aiZone: nextZone);
  }
}
