import 'package:cull/intelligence/math/burst_clusterer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BurstClusterer', () {
    test('3-shot burst picks sharpest smiling Best Pick', () {
      const baseTime = 1700000000000;
      const hash = 0x123456789ABCDEF0;
      final candidates = <ClusterCandidate>[
        const ClusterCandidate(
          id: 'b1',
          dHash: hash,
          createdAtMs: baseTime,
          width: 4000,
          height: 3000,
          laplacianVar: 120,
          eyesOpenProb: 0.2,
          smileProb: 0.1,
        ),
        const ClusterCandidate(
          id: 'b2',
          dHash: hash ^ 0x3, // Hamming = 2 (<= 10)
          createdAtMs: baseTime + 2000,
          width: 4000,
          height: 3000,
          laplacianVar: 210,
          eyesOpenProb: 0.95,
          smileProb: 0.9,
        ),
        const ClusterCandidate(
          id: 'b3',
          dHash: hash ^ 0x1F, // Hamming = 5 (<= 10)
          createdAtMs: baseTime + 5000,
          width: 4000,
          height: 3000,
          laplacianVar: 190,
          eyesOpenProb: 0.8,
          smileProb: 0.2,
        ),
      ];

      final result = BurstClusterer.cluster(candidates);
      expect(result['b1']?.burstGroupId, isNotNull);
      expect(result['b2']?.burstGroupId, result['b1']?.burstGroupId);
      expect(result['b3']?.burstGroupId, result['b1']?.burstGroupId);

      expect(result['b2']?.isBurstBest, isTrue);
      expect(result['b1']?.isBurstBest, isFalse);
      expect(result['b3']?.isBurstBest, isFalse);
      expect(result['b1']?.isDuplicate, isFalse);
      expect(result['b2']?.isDuplicate, isFalse);
      expect(result['b3']?.isDuplicate, isFalse);
    });

    test('2-day-apart duplicate keeps highest resolution copy as primary', () {
      const baseTime = 1700000000000;
      const twoDaysMs = 2 * 24 * 60 * 60 * 1000;
      const hash = 0x0F0F0F0F0F0F0F0F;
      final candidates = <ClusterCandidate>[
        const ClusterCandidate(
          id: 'low-res',
          dHash: hash,
          createdAtMs: baseTime,
          width: 1080,
          height: 1440,
          laplacianVar: 150,
        ),
        const ClusterCandidate(
          id: 'high-res',
          dHash: hash ^ 0x1, // Hamming = 1 (<= 4)
          createdAtMs: baseTime + twoDaysMs,
          width: 4000,
          height: 3000,
          laplacianVar: 150,
        ),
      ];

      final result = BurstClusterer.cluster(candidates);
      expect(result['low-res']?.burstGroupId, isNull);
      expect(result['high-res']?.burstGroupId, isNull);
      expect(result['high-res']?.isDuplicate, isFalse);
      expect(result['low-res']?.isDuplicate, isTrue);
    });

    test('dissimilar shots do not cluster', () {
      const baseTime = 1700000000000;
      final candidates = <ClusterCandidate>[
        const ClusterCandidate(
          id: 'a',
          dHash: 0,
          createdAtMs: baseTime,
          width: 4000,
          height: 3000,
          laplacianVar: 160,
        ),
        const ClusterCandidate(
          id: 'b',
          dHash: 0x0000FFFFFFFFFFFF,
          createdAtMs: baseTime + 1000,
          width: 4000,
          height: 3000,
          laplacianVar: 160,
        ),
      ];

      final result = BurstClusterer.cluster(candidates);
      expect(result['a']?.burstGroupId, isNull);
      expect(result['b']?.burstGroupId, isNull);
      expect(result['a']?.isDuplicate, isFalse);
      expect(result['b']?.isDuplicate, isFalse);
    });
  });
}
