import 'dart:math' as math;
import 'dart:typed_data';

import 'vector_math.dart';

class SemanticCandidate {
  const SemanticCandidate({
    required this.id,
    required this.embeddingVec,
    required this.createdAtMs,
    required this.width,
    required this.height,
    required this.laplacianVar,
    required this.meanLuma,
    required this.stdLuma,
    this.eyesOpenProb,
    this.smileProb,
    this.burstGroupId,
    this.duplicateGroupId,
  });

  final String id;
  final Int8List embeddingVec;
  final int createdAtMs;
  final int width;
  final int height;
  final double laplacianVar;
  final double meanLuma;
  final double stdLuma;
  final double? eyesOpenProb;
  final double? smileProb;
  final String? burstGroupId;
  final String? duplicateGroupId;

  int get pixelCount => width * height;

  /// Up to +30 bonus for balanced exposure (peaks at mid-tone meanLuma ~128).
  double get exposureBalanceBonus {
    if (stdLuma < 14.0) {
      return 0.0;
    }
    final distanceFromMid = (meanLuma - 128.0).abs();
    final factor = (1.0 - (distanceFromMid / 110.0)).clamp(0.0, 1.0);
    return factor * 30.0;
  }

  /// Up to +25 bonus for higher native resolution (caps at 12 MP).
  double get resolutionBonus {
    if (pixelCount <= 0) {
      return 0.0;
    }
    return (math.min(pixelCount, 12000000) / 12000000.0) * 25.0;
  }

  /// Exact Best Shot formula combining sharpness, eye openness, smile,
  /// exposure balance, and resolution.
  double get bestShotQuality =>
      math.min(laplacianVar, 250.0) +
      (80.0 * (eyesOpenProb ?? 0.5)) +
      (50.0 * (smileProb ?? 0.0)) +
      exposureBalanceBonus +
      resolutionBonus;
}

class SemanticClusterAssignment {
  const SemanticClusterAssignment({
    this.semanticClusterId,
    this.isClusterBest = false,
    this.clusterBestMediaId,
  });

  static const SemanticClusterAssignment none = SemanticClusterAssignment();

  final String? semanticClusterId;
  final bool isClusterBest;
  final String? clusterBestMediaId;
}

/// Pure-Dart cross-angle semantic lookalike clusterer powered by cosine
/// similarity on unit-normalized [Int8List] neural embeddings.
abstract final class SemanticClusterer {
  static const double highConfidence24hThreshold = 0.88;
  static const double highConfidenceAnyTimeThreshold = 0.92;
  static const double sessionLookalikeThreshold = 0.83;

  static const int window24HoursMs = 24 * 60 * 60 * 1000;
  static const int window15MinutesMs = 15 * 60 * 1000;

  static Map<String, SemanticClusterAssignment> cluster(
    List<SemanticCandidate> candidates,
  ) {
    final n = candidates.length;
    if (n == 0) {
      return const <String, SemanticClusterAssignment>{};
    }

    final sorted = List<SemanticCandidate>.of(candidates)
      ..sort((a, b) {
        final tsCompare = a.createdAtMs.compareTo(b.createdAtMs);
        if (tsCompare != 0) {
          return tsCompare;
        }
        return a.id.compareTo(b.id);
      });

    final uf = _UnionFind(n);

    for (var i = 0; i < n; i++) {
      final a = sorted[i];
      if (a.embeddingVec.isEmpty) {
        continue;
      }
      for (var j = i + 1; j < n; j++) {
        final b = sorted[j];
        if (b.embeddingVec.isEmpty ||
            b.embeddingVec.length != a.embeddingVec.length) {
          continue;
        }

        // Skip items already grouped in the exact same 20s burst or exact dHash duplicate.
        if (a.burstGroupId != null && a.burstGroupId == b.burstGroupId) {
          continue;
        }
        if (a.duplicateGroupId != null &&
            a.duplicateGroupId == b.duplicateGroupId) {
          continue;
        }

        final deltaMs = (b.createdAtMs - a.createdAtMs).abs();
        final sim = VectorMath.cosineSimilarityInt8(
          a.embeddingVec,
          b.embeddingVec,
        );

        final isMatch =
            sim >= highConfidenceAnyTimeThreshold ||
            (deltaMs <= window24HoursMs && sim >= highConfidence24hThreshold) ||
            (deltaMs <= window15MinutesMs && sim >= sessionLookalikeThreshold);

        if (isMatch) {
          uf.union(i, j);
        }
      }
    }

    final groups = <int, List<int>>{};
    for (var i = 0; i < n; i++) {
      final root = uf.find(i);
      groups.putIfAbsent(root, () => <int>[]).add(i);
    }

    final result = <String, SemanticClusterAssignment>{};
    for (final indices in groups.values) {
      if (indices.length < 2) {
        result[sorted[indices.first].id] = SemanticClusterAssignment.none;
        continue;
      }

      final earliest = sorted[indices.first].createdAtMs;
      final sortedIds = indices.map((idx) => sorted[idx].id).toList()..sort();
      final clusterId = 'sem_${earliest}_${sortedIds.first}';

      var bestIdx = indices.first;
      for (var k = 1; k < indices.length; k++) {
        final candidateIdx = indices[k];
        if (_compareWinner(sorted[candidateIdx], sorted[bestIdx]) < 0) {
          bestIdx = candidateIdx;
        }
      }
      final winnerId = sorted[bestIdx].id;

      for (final idx in indices) {
        result[sorted[idx].id] = SemanticClusterAssignment(
          semanticClusterId: clusterId,
          isClusterBest: idx == bestIdx,
          clusterBestMediaId: winnerId,
        );
      }
    }

    return result;
  }

  static int _compareWinner(SemanticCandidate a, SemanticCandidate b) {
    final qualityCompare = b.bestShotQuality.compareTo(a.bestShotQuality);
    if (qualityCompare != 0) {
      return qualityCompare;
    }
    final resCompare = b.pixelCount.compareTo(a.pixelCount);
    if (resCompare != 0) {
      return resCompare;
    }
    final tsCompare = a.createdAtMs.compareTo(b.createdAtMs);
    if (tsCompare != 0) {
      return tsCompare;
    }
    return a.id.compareTo(b.id);
  }
}

class _UnionFind {
  _UnionFind(int size) : _parent = List<int>.generate(size, (i) => i);

  final List<int> _parent;

  int find(int x) {
    var root = x;
    while (_parent[root] != root) {
      root = _parent[root];
    }
    var current = x;
    while (_parent[current] != root) {
      final next = _parent[current];
      _parent[current] = root;
      current = next;
    }
    return root;
  }

  void union(int a, int b) {
    final ra = find(a);
    final rb = find(b);
    if (ra != rb) {
      _parent[rb] = ra;
    }
  }
}
