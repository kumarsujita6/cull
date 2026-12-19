import 'package:cull/intelligence/math/scoring_engine.dart';
import 'package:cull/intelligence/models/cull_badge.dart';
import 'package:cull/intelligence/models/tier2_signals.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 19);

  group('ScoringEngine.evaluate', () {
    test('clamps extreme junk to 100 and extreme keeper to 0', () {
      final extremeJunk = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 5, // +35
          meanLuma: 4, // dark pocket +45
          stdLuma: 2,
          isScreenshot: false,
          albumName: 'WhatsApp Images', // +15
          createdAt: now,
          now: now,
          isDuplicate: true, // +40
          ocrCategory: OcrCategory.ephemeral, // +30
        ),
      );
      expect(extremeJunk.cullScore, 100);
      expect(extremeJunk.primaryBadge, CullBadge.darkPocketShot);

      final extremeKeeper = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 220, // -10
          meanLuma: 130,
          stdLuma: 50,
          isScreenshot: false,
          albumName: 'Camera', // 0
          createdAt: now,
          now: now,
          inBurst: true,
          isBurstBest: true, // -25
          faceCount: 1,
          eyesOpenProb: 0.95,
          smileProb: 0.9, // -35
        ),
      );
      expect(extremeKeeper.cullScore, 0);
      expect(extremeKeeper.primaryBadge, CullBadge.bestPick);
    });

    test('Document Shield takes highest badge priority over dark/duplicate/ephemeral', () {
      final result = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 10,
          meanLuma: 5,
          stdLuma: 3,
          isScreenshot: true,
          albumName: 'Screenshots',
          createdAt: now.subtract(const Duration(days: 60)),
          now: now,
          isDuplicate: true,
          ocrCategory: OcrCategory.document,
        ),
      );
      expect(result.primaryBadge, CullBadge.possibleDocument);
    });

    test('enforces badge priority between pocket shot, duplicate, runner-up, eyes closed, and blur', () {
      final overexposed = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 10,
          meanLuma: 250,
          stdLuma: 4,
          isScreenshot: false,
          albumName: 'Camera',
          createdAt: now,
          now: now,
          isDuplicate: true,
        ),
      );
      expect(overexposed.primaryBadge, CullBadge.overexposed);

      final dupOverRunnerUp = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 10,
          meanLuma: 120,
          stdLuma: 40,
          isScreenshot: false,
          albumName: 'Camera',
          createdAt: now,
          now: now,
          inBurst: true,
          isBurstBest: false,
          isDuplicate: true,
        ),
      );
      expect(dupOverRunnerUp.primaryBadge, CullBadge.duplicate);

      final runnerUpOverEyes = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 10,
          meanLuma: 120,
          stdLuma: 40,
          isScreenshot: false,
          albumName: 'Camera',
          createdAt: now,
          now: now,
          inBurst: true,
          isBurstBest: false,
          faceCount: 1,
          eyesOpenProb: 0.1,
        ),
      );
      expect(runnerUpOverEyes.primaryBadge, CullBadge.burstRunnerUp);

      final eyesOverBlur = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 15,
          meanLuma: 120,
          stdLuma: 40,
          isScreenshot: false,
          albumName: 'Camera',
          createdAt: now,
          now: now,
          faceCount: 1,
          eyesOpenProb: 0.1,
        ),
      );
      expect(eyesOverBlur.primaryBadge, CullBadge.eyesClosed);
    });

    test('screenshot skips blur penalty and flags old screenshots (>30 days)', () {
      final oldShot = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 5, // ignored for screenshots
          meanLuma: 128,
          stdLuma: 5, // ignored for screenshots
          isScreenshot: true,
          albumName: 'Screenshots',
          createdAt: now.subtract(const Duration(days: 45)),
          now: now,
        ),
      );
      // 50 + 0 (blur skipped) + 0 (flat skipped) + 35 (screenshot 20 + old 15) = 85
      expect(oldShot.cullScore, 85);
      expect(oldShot.primaryBadge, CullBadge.oldScreenshot);
    });

    test('smiling portrait produces strong keeper score and greatPortrait badge', () {
      final portrait = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 180, // -10
          meanLuma: 130,
          stdLuma: 45,
          isScreenshot: false,
          albumName: 'Camera',
          createdAt: now,
          now: now,
          faceCount: 2,
          eyesOpenProb: 0.9,
          smileProb: 0.85, // -35
        ),
      );
      // 50 - 10 - 35 = 5
      expect(portrait.cullScore, 5);
      expect(portrait.primaryBadge, CullBadge.greatPortrait);
      expect(CullScoreTier.fromScore(portrait.cullScore), CullScoreTier.strongKeeper);
    });

    test('soft focus label distinguishes laplacian 30..75 from severe blur <30', () {
      expect(CullBadge.blurry.labelFor(laplacianVar: 20), 'Blurry');
      expect(CullBadge.blurry.labelFor(laplacianVar: 50), 'Soft Focus');
    });
  });
}
