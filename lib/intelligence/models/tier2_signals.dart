enum OcrCategory {
  none('none'),
  document('document'),
  ephemeral('ephemeral');

  const OcrCategory(this.dbValue);

  final String dbValue;

  static OcrCategory fromDbValue(String value) {
    return switch (value) {
      'document' => OcrCategory.document,
      'ephemeral' => OcrCategory.ephemeral,
      _ => OcrCategory.none,
    };
  }
}

enum AiZone {
  safeClean('safe_clean'),
  smartSuggest('smart_suggest'),
  protected('protected');

  const AiZone(this.dbValue);

  final String dbValue;

  static AiZone? fromDbValue(String? value) {
    return switch (value) {
      'safe_clean' => AiZone.safeClean,
      'smart_suggest' => AiZone.smartSuggest,
      'protected' => AiZone.protected,
      _ => null,
    };
  }
}

class Tier2Signals {
  const Tier2Signals({
    this.faceCount = 0,
    this.eyesOpenProb,
    this.smileProb,
    this.ocrCategory = OcrCategory.none,
    this.ocrText = '',
    this.sceneLabels = const <String>[],
  });

  static const Tier2Signals empty = Tier2Signals();

  final int faceCount;
  final double? eyesOpenProb;
  final double? smileProb;
  final OcrCategory ocrCategory;

  /// Transient OCR text used only in-memory for meme/forward greeting detection.
  /// Never persisted verbatim to SQLite.
  final String ocrText;

  /// Top lowercase offline ML Kit scene labels (max 5).
  final List<String> sceneLabels;
}
