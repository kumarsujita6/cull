import 'package:cull/intelligence/math/meme_detector.dart';
import 'package:cull/intelligence/math/scoring_engine.dart';
import 'package:cull/intelligence/models/cull_badge.dart';
import 'package:cull/intelligence/models/tier2_signals.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MemeDetector.score', () {
    test('flags WhatsApp poster with "Good Morning" as memeOrForward', () {
      final score = MemeDetector.score(
        sceneLabels: const <String>['poster', 'font'],
        albumName: 'WhatsApp Images',
        ocrCategory: OcrCategory.none,
        ocrText: 'Good Morning! Share with your friends',
      );
      expect(score, greaterThanOrEqualTo(0.65));

      final output = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 180,
          meanLuma: 140,
          stdLuma: 50,
          isScreenshot: false,
          albumName: 'WhatsApp Images',
          createdAt: DateTime(2026, 12, 19),
          now: DateTime(2026, 12, 19),
          sceneLabels: const <String>['poster', 'font'],
          memeScore: score,
        ),
      );
      expect(output.primaryBadge, CullBadge.memeOrForward);
      expect(output.cullScore, greaterThanOrEqualTo(80));
    });

    test('Document Shield forces memeScore == 0.0 for Aadhaar/Invoice/Marksheet inside WhatsApp', () {
      final score = MemeDetector.score(
        sceneLabels: const <String>['poster', 'text', 'font'],
        albumName: 'WhatsApp Images',
        ocrCategory: OcrCategory.document,
        ocrText: 'Government of India Aadhaar Card Invoice Marksheet Good Morning',
      );
      expect(score, 0.0);

      final output = ScoringEngine.evaluate(
        ScoringInput(
          laplacianVar: 180,
          meanLuma: 140,
          stdLuma: 50,
          isScreenshot: false,
          albumName: 'WhatsApp Images',
          createdAt: DateTime(2026, 12, 19),
          now: DateTime(2026, 12, 19),
          ocrCategory: OcrCategory.document,
          sceneLabels: const <String>['poster', 'text'],
          memeScore: 0.95, // Even if stale high score arrives, Document Shield wins.
        ),
      );
      expect(output.primaryBadge, CullBadge.possibleDocument);
    });

    test('clean camera nature photo scores < 0.2', () {
      final score = MemeDetector.score(
        sceneLabels: const <String>['sunset', 'mountain', 'sky'],
        albumName: 'Camera',
        ocrCategory: OcrCategory.none,
        ocrText: '',
      );
      expect(score, lessThan(0.2));
    });
  });
}
