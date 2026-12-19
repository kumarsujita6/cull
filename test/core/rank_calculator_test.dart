import 'package:cull/core/utils/rank_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const mb = 1024 * 1024;
  const gb = 1024 * mb;

  group('RankCalculator.evaluate', () {
    test('handles zero and negative bytes as Clutter Scout', () {
      final zero = RankCalculator.evaluate(0);
      expect(zero.currentRank.name, 'Clutter Scout');
      expect(zero.nextRank?.name, 'Shutter Sifter');
      expect(zero.progress, 0.0);
      expect(zero.bytesToNext, 100 * mb);

      final negative = RankCalculator.evaluate(-500);
      expect(negative.currentRank.name, 'Clutter Scout');
      expect(negative.totalFreedBytes, 0);
    });

    test('calculates mid-tier progress accurately', () {
      final mid = RankCalculator.evaluate(50 * mb);
      expect(mid.currentRank.name, 'Clutter Scout');
      expect(mid.nextRank?.name, 'Shutter Sifter');
      expect(mid.progress, closeTo(0.5, 0.0001));
      expect(mid.bytesToNext, 50 * mb);
    });

    test('walks every rank threshold cleanly', () {
      expect(RankCalculator.evaluate(100 * mb).currentRank.name, 'Shutter Sifter');
      expect(RankCalculator.evaluate(500 * mb).currentRank.name, 'Storage Sniper');
      expect(RankCalculator.evaluate(2 * gb).currentRank.name, 'Byte Hunter');
      expect(RankCalculator.evaluate(5 * gb).currentRank.name, 'Archive Architect');
      final max = RankCalculator.evaluate(15 * gb);
      expect(max.currentRank.name, 'Gallery Zen Master');
      expect(max.isMaxRank, isTrue);
      expect(max.progress, 1.0);
      expect(max.bytesToNext, 0);
    });

    test('handles values well above maximum rank', () {
      final huge = RankCalculator.evaluate(100 * gb);
      expect(huge.currentRank.name, 'Gallery Zen Master');
      expect(huge.nextRank, isNull);
      expect(huge.progress, 1.0);
    });
  });
}
