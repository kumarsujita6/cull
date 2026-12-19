import '../models/tier2_signals.dart';

abstract final class OcrClassifier {
  static final List<RegExp> _documentPatterns = _compilePatterns(const <String>[
    'aadhaar',
    'uidai',
    'government of india',
    'income tax',
    'permanent account',
    'pan card',
    'passport',
    'driving licence',
    'driving license',
    'marksheet',
    'certificate',
    'policy no',
    'receipt no',
    'invoice',
    'gstin',
    'ifsc',
  ]);

  static final List<RegExp> _ephemeralPatterns =
      _compilePatterns(const <String>[
        'otp',
        'one time password',
        'verification code',
        'do not share',
        'valid for',
        'paid to',
        'upi ref',
        'utr',
        'transaction successful',
        'debited',
        'credited',
        'out for delivery',
        'order placed',
        'arriving today',
        'tracking id',
      ]);

  static List<RegExp> _compilePatterns(List<String> keywords) {
    return keywords
        .map(
          (keyword) => RegExp(
            r'\b' + RegExp.escape(keyword).replaceAll(r'\ ', r'\s+') + r'\b',
            caseSensitive: false,
          ),
        )
        .toList(growable: false);
  }

  /// Classifies extracted OCR text. Document Shield always beats Ephemeral Junk.
  static OcrCategory classify(String rawText) {
    final normalized = rawText.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.isEmpty) {
      return OcrCategory.none;
    }

    for (final pattern in _documentPatterns) {
      if (pattern.hasMatch(normalized)) {
        return OcrCategory.document;
      }
    }
    for (final pattern in _ephemeralPatterns) {
      if (pattern.hasMatch(normalized)) {
        return OcrCategory.ephemeral;
      }
    }
    return OcrCategory.none;
  }
}
