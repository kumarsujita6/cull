import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cull/intelligence/math/color_grid_descriptor.dart';
import 'package:cull/intelligence/math/scoring_engine.dart';
import 'package:cull/intelligence/math/semantic_clusterer.dart';
import 'package:cull/intelligence/math/vector_math.dart';
import 'package:cull/intelligence/models/cull_badge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VectorMath', () {
    test('L2 normalizes, quantizes accurately to Int8, and computes cosine similarity', () {
      final raw = Float32List.fromList(const <double>[3.0, 4.0, 0.0, 0.0]);
      final unit = VectorMath.l2Normalize(raw);
      expect(unit[0], closeTo(0.6, 1e-6));
      expect(unit[1], closeTo(0.8, 1e-6));

      final q = VectorMath.quantizeToInt8(unit);
      expect(q[0], 76); // round(0.6 * 127)
      expect(q[1], 102); // round(0.8 * 127)
      final dq = VectorMath.dequantizeFromInt8(q);
      expect(dq[0], closeTo(0.6, 0.01));
      expect(dq[1], closeTo(0.8, 0.01));

      expect(VectorMath.cosineSimilarityInt8(q, q), closeTo(1.0, 1e-6));

      final orthogonal = Int8List.fromList(const <int>[0, 0, 127, 0]);
      expect(VectorMath.cosineSimilarityInt8(q, orthogonal), closeTo(0.0, 1e-6));

      final opposite = Int8List.fromList(q.map((v) => -v).toList());
      expect(VectorMath.cosineSimilarityInt8(q, opposite), closeTo(-1.0, 1e-6));
    });
  });

  group('SemanticClusterer', () {
    final baseMs = DateTime(2026, 12, 19, 10).millisecondsSinceEpoch;

    test('clusters cross-angle lookalikes (cosine >= 0.88) and crowns Best Shot', () {
      final vBase = VectorMath.normalizeAndQuantize(const <double>[1.0, 0.0, 0.0, 0.0]);
      final vSimilar = VectorMath.normalizeAndQuantize(const <double>[0.94, 0.34, 0.0, 0.0]); // cos ~0.94
      final vUnrelated = VectorMath.normalizeAndQuantize(const <double>[0.0, 0.0, 1.0, 0.0]); // cos 0.0

      expect(VectorMath.cosineSimilarityInt8(vBase, vSimilar), greaterThanOrEqualTo(0.88));
      expect(VectorMath.cosineSimilarityInt8(vBase, vUnrelated), lessThan(0.7));

      final candidates = <SemanticCandidate>[
        SemanticCandidate(
          id: 'angle-weak',
          embeddingVec: vBase,
          createdAtMs: baseMs,
          width: 3000,
          height: 4000,
          laplacianVar: 80,
          meanLuma: 120,
          stdLuma: 40,
          eyesOpenProb: 0.4,
          smileProb: 0.1,
        ),
        SemanticCandidate(
          id: 'angle-best',
          embeddingVec: vSimilar,
          createdAtMs: baseMs + 60 * 60 * 1000, // 1 hour later
          width: 4000,
          height: 3000,
          laplacianVar: 230,
          meanLuma: 128,
          stdLuma: 45,
          eyesOpenProb: 0.95,
          smileProb: 0.85,
        ),
        SemanticCandidate(
          id: 'unrelated',
          embeddingVec: vUnrelated,
          createdAtMs: baseMs + 1000,
          width: 4000,
          height: 3000,
          laplacianVar: 150,
          meanLuma: 128,
          stdLuma: 40,
        ),
      ];

      final assignments = SemanticClusterer.cluster(candidates);
      final weak = assignments['angle-weak']!;
      final best = assignments['angle-best']!;
      final solo = assignments['unrelated']!;

      expect(weak.semanticClusterId, isNotNull);
      expect(best.semanticClusterId, weak.semanticClusterId);
      expect(best.isClusterBest, isTrue);
      expect(best.clusterBestMediaId, 'angle-best');
      expect(weak.isClusterBest, isFalse);
      expect(weak.clusterBestMediaId, 'angle-best');
      expect(solo.semanticClusterId, isNull);

      // Verify ScoringEngine badges for winner and weaker sibling.
      final weakScore = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 120,
          meanLuma: 120,
          stdLuma: 40,
          isScreenshot: false,
          albumName: 'Camera',
          createdAt: DateTime(2026, 12, 19),
          now: DateTime(2026, 12, 19),
          inSemanticCluster: true,
          isSemanticClusterBest: false,
        ),
      );
      expect(weakScore.primaryBadge, CullBadge.weakerLookalike);
      expect(weakScore.cullScore, 78); // 50 + 28

      final bestScore = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 230,
          meanLuma: 128,
          stdLuma: 45,
          isScreenshot: false,
          albumName: 'Camera',
          createdAt: DateTime(2026, 12, 19),
          now: DateTime(2026, 12, 19),
          inSemanticCluster: true,
          isSemanticClusterBest: true,
        ),
      );
      expect(bestScore.primaryBadge, CullBadge.bestPick);
      expect(bestScore.cullScore, 25); // 50 - 10 (sharp) - 15 (bestPick)
    });

    test('skips pairs already in the exact same 20s burst or duplicate group', () {
      final v = VectorMath.normalizeAndQuantize(const <double>[1.0, 0.0, 0.0, 0.0]);
      final assignments = SemanticClusterer.cluster(<SemanticCandidate>[
        SemanticCandidate(
          id: 'b1',
          embeddingVec: v,
          createdAtMs: baseMs,
          width: 4000,
          height: 3000,
          laplacianVar: 100,
          meanLuma: 128,
          stdLuma: 40,
          burstGroupId: 'burst_1',
        ),
        SemanticCandidate(
          id: 'b2',
          embeddingVec: v,
          createdAtMs: baseMs + 1000,
          width: 4000,
          height: 3000,
          laplacianVar: 120,
          meanLuma: 128,
          stdLuma: 40,
          burstGroupId: 'burst_1',
        ),
      ]);
      expect(assignments['b1']?.semanticClusterId, isNull);
      expect(assignments['b2']?.semanticClusterId, isNull);
    });
  });

  group('ColorGridDescriptor', () {
    test('produces deterministic unit-normalized 64-dim Int8 vector', () {
      const width = 16;
      const height = 16;
      final rgb = Uint8List(width * height * 3);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final i = (y * width + x) * 3;
          rgb[i] = (x * 16).clamp(0, 255);
          rgb[i + 1] = (y * 16).clamp(0, 255);
          rgb[i + 2] = ((x + y) * 8).clamp(0, 255);
        }
      }

      final v1 = ColorGridDescriptor.computeFromRgb(
        rgb: rgb,
        width: width,
        height: height,
      );
      final v2 = ColorGridDescriptor.computeFromRgb(
        rgb: rgb,
        width: width,
        height: height,
      );

      expect(v1.length, 64);
      expect(v1, equals(v2));

      var sumSq = 0.0;
      for (final val in v1) {
        sumSq += (val / 127.0) * (val / 127.0);
      }
      expect(math.sqrt(sumSq), closeTo(1.0, 0.08));
    });
  });
}
