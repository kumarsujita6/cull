import 'package:cull/intelligence/math/ocr_classifier.dart';
import 'package:cull/intelligence/models/tier2_signals.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OcrClassifier.classify', () {
    test('classifies OTP and verification messages as ephemeral', () {
      expect(
        OcrClassifier.classify('Your OTP is 482910. Valid for 5 minutes. Do not share.'),
        OcrCategory.ephemeral,
      );
      expect(
        OcrClassifier.classify('Verification code: 123456'),
        OcrCategory.ephemeral,
      );
    });

    test('classifies UPI and delivery messages as ephemeral', () {
      expect(
        OcrClassifier.classify('Paid to Coffee Shop. UPI Ref 987654321. Transaction successful.'),
        OcrCategory.ephemeral,
      );
      expect(
        OcrClassifier.classify('Out for delivery • Arriving today • Tracking ID AB123'),
        OcrCategory.ephemeral,
      );
    });

    test('classifies Aadhaar, PAN, and Marksheet as document', () {
      expect(
        OcrClassifier.classify('Government of India - UIDAI - Aadhaar Card'),
        OcrCategory.document,
      );
      expect(
        OcrClassifier.classify('Income Tax Department • Permanent Account Number • PAN Card'),
        OcrCategory.document,
      );
      expect(
        OcrClassifier.classify('Final Semester Marksheet and Provisional Certificate'),
        OcrCategory.document,
      );
    });

    test('Anti-Regret Document Shield beats ephemeral when both match', () {
      expect(
        OcrClassifier.classify(
          'Tax Invoice #INV-2026 GSTIN 27ABCDE1234F1Z5 • Paid to ACME • UTR 556677',
        ),
        OcrCategory.document,
      );
    });

    test('random non-matching text returns none without substring false positives', () {
      expect(
        OcrClassifier.classify('Had warm butter toast near the mobile hotspot today!'),
        OcrCategory.none,
      );
      expect(OcrClassifier.classify('   '), OcrCategory.none);
    });
  });
}
