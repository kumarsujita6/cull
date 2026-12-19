import 'package:cull/intelligence/math/adaptive_learner.dart';
import 'package:cull/intelligence/math/scoring_engine.dart';
import 'package:cull/intelligence/models/cull_badge.dart';
import 'package:cull/intelligence/models/preference_weight.dart';
import 'package:cull/intelligence/models/tier2_signals.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AdaptiveLearner', () {
    test('rescuing pet photos decreases label:dog weight clamped at -25.0', () {
      var weights = <String, PreferenceWeight>{};
      final keys = AdaptiveLearner.extractFeatureKeys(
        sceneLabels: const <String>['dog', 'puppy', 'outdoor'],
        primaryBadge: CullBadge.petMemory,
        albumName: 'Camera',
      );
      expect(keys, contains('label:dog'));
      expect(keys, contains('label:puppy'));
      expect(keys, isNot(contains('label:outdoor'))); // top 2 labels only

      for (var i = 0; i < 12; i++) {
        final updates = AdaptiveLearner.applyFeedback(
          existingWeights: weights,
          featureKeys: keys,
          isRescue: true,
          nowMs: 1700000000000 + i,
        );
        weights = Map<String, PreferenceWeight>.of(weights);
        for (final entry in updates) {
          weights[entry.featureKey] = entry;
        }
      }

      expect(weights['label:dog']?.weight, -25.0);
      expect(weights['label:dog']?.rescues, 12);
      expect(
        AdaptiveLearner.computePersonalDelta(
          weightsByKey: weights,
          featureKeys: keys,
        ),
        -25,
      );
    });

    test('manually trashing memes increases badge:memeOrForward weight clamped at +25.0', () {
      var weights = <String, PreferenceWeight>{};
      final keys = AdaptiveLearner.extractFeatureKeys(
        sceneLabels: const <String>['poster'],
        primaryBadge: CullBadge.memeOrForward,
        albumName: 'WhatsApp Images',
      );

      for (var i = 0; i < 15; i++) {
        final updates = AdaptiveLearner.applyFeedback(
          existingWeights: weights,
          featureKeys: keys,
          isRescue: false,
          nowMs: 1700000000000 + i,
        );
        weights = Map<String, PreferenceWeight>.of(weights);
        for (final entry in updates) {
          weights[entry.featureKey] = entry;
        }
      }

      expect(weights['badge:memeOrForward']?.weight, 25.0);
      expect(weights['badge:memeOrForward']?.manualTrashes, 15);
      expect(
        AdaptiveLearner.computePersonalDelta(
          weightsByKey: weights,
          featureKeys: keys,
        ),
        25,
      );

      final summary = AdaptiveLearner.summarizeLearnedPreferences(weights.values);
      expect(summary.cleanedTraits, isNotEmpty);
    });

    test('ScoringEngine applies personalDelta accurately and NEVER overrides possibleDocument', () {
      final now = DateTime(2026, 12, 19);

      final base = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 150,
          meanLuma: 128,
          stdLuma: 40,
          isScreenshot: false,
          albumName: 'Camera',
          createdAt: now,
          now: now,
          personalDelta: 0,
        ),
      );
      final boosted = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 150,
          meanLuma: 128,
          stdLuma: 40,
          isScreenshot: false,
          albumName: 'Camera',
          createdAt: now,
          now: now,
          personalDelta: 20,
        ),
      );
      expect(boosted.cullScore, base.cullScore + 20);

      final docWithMaxPenalty = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 150,
          meanLuma: 128,
          stdLuma: 40,
          isScreenshot: true,
          albumName: 'Screenshots',
          createdAt: now.subtract(const Duration(days: 60)),
          now: now,
          ocrCategory: OcrCategory.document,
          personalDelta: 25,
        ),
      );
      final docNoPenalty = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 150,
          meanLuma: 128,
          stdLuma: 40,
          isScreenshot: true,
          albumName: 'Screenshots',
          createdAt: now.subtract(const Duration(days: 60)),
          now: now,
          ocrCategory: OcrCategory.document,
          personalDelta: 0,
        ),
      );
      expect(docWithMaxPenalty.primaryBadge, CullBadge.possibleDocument);
      expect(docWithMaxPenalty.cullScore, docNoPenalty.cullScore);
    });
  });
}
