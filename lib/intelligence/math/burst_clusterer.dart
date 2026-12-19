import 'dart:math' as math;

import 'dhash.dart';

class ClusterCandidate {
  const ClusterCandidate({
    required this.id,
    required this.dHash,
    required this.createdAtMs,
    required this.width,
    required this.height,
    required this.laplacianVar,
    this.eyesOpenProb,
    this.smileProb,
  });

  final String id;
  final int dHash;
  final int createdAtMs;
  final int width;
  final int height;
  final double laplacianVar;
  final double? eyesOpenProb;
  final double? smileProb;

  int get pixelCount => width * height;

  double get burstQualityScore =>
      math.min(laplacianVar, 250.0) +
      (80.0 * (eyesOpenProb ?? 0.5)) +
      (50.0 * (smileProb ?? 0.0));
}

class ClusterAssignment {
  const ClusterAssignment({
    this.burstGroupId,
    this.isBurstBest = false,
    this.isDuplicate = false,
    this.duplicateGroupId,
    this.duplicateCopyIndex = 0,
    this.duplicateCopyCount = 0,
  });

  static const ClusterAssignment none = ClusterAssignment();

  final String? burstGroupId;
  final bool isBurstBest;
  final bool isDuplicate;
  final String? duplicateGroupId;
  final int duplicateCopyIndex;
  final int duplicateCopyCount;
}

class BurstClusterer {
  static const int burstMaxHamming = 10;
  static const int burstMaxDeltaMs = 20 * 1000;
  static const int duplicateMaxHamming = 4;

  static Map<String, ClusterAssignment> cluster(
    List<ClusterCandidate> candidates,
  ) {
    final n = candidates.length;
    if (n == 0) {
      return const <String, ClusterAssignment>{};
    }

    final sorted = List<ClusterCandidate>.of(candidates)
      ..sort((a, b) {
        final tsCompare = a.createdAtMs.compareTo(b.createdAtMs);
        if (tsCompare != 0) {
          return tsCompare;
        }
        return a.id.compareTo(b.id);
      });

    // 1. Burst groups (Hamming <= 10 AND |Δt| <= 20s).
    final burstUf = _UnionFind(n);
    for (var i = 0; i < n; i++) {
      final a = sorted[i];
      for (var j = i + 1; j < n; j++) {
        final b = sorted[j];
        if (b.createdAtMs - a.createdAtMs > burstMaxDeltaMs) {
          break;
        }
        if (hammingDistance(a.dHash, b.dHash) <= burstMaxHamming) {
          burstUf.union(i, j);
        }
      }
    }

    final burstGroups = <int, List<int>>{};
    for (var i = 0; i < n; i++) {
      final root = burstUf.find(i);
      burstGroups.putIfAbsent(root, () => <int>[]).add(i);
    }

    final burstGroupIdByIndex = List<String?>.filled(n, null);
    final isBurstBestByIndex = List<bool>.filled(n, false);

    for (final indices in burstGroups.values) {
      if (indices.length < 2) {
        continue;
      }
      final earliest = sorted[indices.first].createdAtMs;
      final sortedIds = indices.map((idx) => sorted[idx].id).toList()..sort();
      final groupId = 'burst_${earliest}_${sortedIds.first}';

      var bestIdx = indices.first;
      for (var k = 1; k < indices.length; k++) {
        final candidateIdx = indices[k];
        if (_compareBurstWinner(sorted[candidateIdx], sorted[bestIdx]) < 0) {
          bestIdx = candidateIdx;
        }
      }

      for (final idx in indices) {
        burstGroupIdByIndex[idx] = groupId;
        isBurstBestByIndex[idx] = idx == bestIdx;
      }
    }

    // 2. Exact / re-saved duplicates (Hamming <= 4 outside the same burst).
    final dupUf = _UnionFind(n);
    for (var i = 0; i < n; i++) {
      final a = sorted[i];
      final aBurst = burstGroupIdByIndex[i];
      for (var j = i + 1; j < n; j++) {
        final b = sorted[j];
        final bBurst = burstGroupIdByIndex[j];
        if (aBurst != null && aBurst == bBurst) {
          continue;
        }
        if (hammingDistance(a.dHash, b.dHash) <= duplicateMaxHamming) {
          dupUf.union(i, j);
        }
      }
    }

    final dupGroups = <int, List<int>>{};
    for (var i = 0; i < n; i++) {
      final root = dupUf.find(i);
      dupGroups.putIfAbsent(root, () => <int>[]).add(i);
    }

    final isDuplicateByIndex = List<bool>.filled(n, false);
    final dupGroupIdByIndex = List<String?>.filled(n, null);
    final dupCopyIndexByIndex = List<int>.filled(n, 0);
    final dupCopyCountByIndex = List<int>.filled(n, 0);
    for (final indices in dupGroups.values) {
      if (indices.length < 2) {
        continue;
      }
      final sortedIds = indices.map((idx) => sorted[idx].id).toList()..sort();
      final groupId = 'dup_${sortedIds.first}';
      var primaryIdx = indices.first;
      for (var k = 1; k < indices.length; k++) {
        final candidateIdx = indices[k];
        if (_compareDuplicatePrimary(sorted[candidateIdx], sorted[primaryIdx]) <
            0) {
          primaryIdx = candidateIdx;
        }
      }
      final orderedCopies = <int>[
        primaryIdx,
        ...indices.where((idx) => idx != primaryIdx),
      ];
      for (var position = 0; position < orderedCopies.length; position++) {
        final idx = orderedCopies[position];
        dupGroupIdByIndex[idx] = groupId;
        dupCopyIndexByIndex[idx] = position + 1;
        dupCopyCountByIndex[idx] = orderedCopies.length;
        isDuplicateByIndex[idx] = idx != primaryIdx;
      }
    }

    final result = <String, ClusterAssignment>{};
    for (var i = 0; i < n; i++) {
      result[sorted[i].id] = ClusterAssignment(
        burstGroupId: burstGroupIdByIndex[i],
        isBurstBest: isBurstBestByIndex[i],
        isDuplicate: isDuplicateByIndex[i],
        duplicateGroupId: dupGroupIdByIndex[i],
        duplicateCopyIndex: dupCopyIndexByIndex[i],
        duplicateCopyCount: dupCopyCountByIndex[i],
      );
    }
    return result;
  }

  static int _compareBurstWinner(ClusterCandidate a, ClusterCandidate b) {
    final qualityCompare = b.burstQualityScore.compareTo(a.burstQualityScore);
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

  static int _compareDuplicatePrimary(ClusterCandidate a, ClusterCandidate b) {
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
