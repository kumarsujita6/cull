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

class Tier2Signals {
  const Tier2Signals({
    this.faceCount = 0,
    this.eyesOpenProb,
    this.smileProb,
    this.ocrCategory = OcrCategory.none,
  });

  static const Tier2Signals empty = Tier2Signals();

  final int faceCount;
  final double? eyesOpenProb;
  final double? smileProb;
  final OcrCategory ocrCategory;
}
