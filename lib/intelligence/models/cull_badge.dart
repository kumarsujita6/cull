enum CullScoreTier {
  highJunk(0xFFFF453A, 'High-Confidence Junk'),
  likelyClutter(0xFFFFD60A, 'Likely Clutter'),
  neutral(0xFF8E8E93, 'Neutral'),
  strongKeeper(0xFF30D158, 'Strong Keeper');

  const CullScoreTier(this.argb, this.label);

  final int argb;
  final String label;

  static CullScoreTier fromScore(int score) {
    if (score >= 80) {
      return CullScoreTier.highJunk;
    }
    if (score >= 55) {
      return CullScoreTier.likelyClutter;
    }
    if (score >= 30) {
      return CullScoreTier.neutral;
    }
    return CullScoreTier.strongKeeper;
  }
}

/// Ordered strictly by display priority (lower index = higher priority).
enum CullBadge {
  possibleDocument('Possible Document', 'shield', 0xFF30D158),
  darkPocketShot('Dark Pocket Shot', 'dark_mode', 0xFFFF453A),
  overexposed('Overexposed', 'brightness', 0xFFFF453A),
  duplicate('Duplicate', 'copy', 0xFFFF453A),
  burstRunnerUp('Burst Runner-Up', 'burst', 0xFFFFD60A),
  weakerLookalike('Weaker Angle', 'compare', 0xFFFFD60A),
  eyesClosed('Eyes Closed', 'eye_off', 0xFFFFD60A),
  tempScreenshot('Temp Screenshot', 'receipt', 0xFFFFD60A),
  memeOrForward('Meme / Forward', 'forum', 0xFFFFD60A),
  blurry('Blurry', 'blur', 0xFFFF453A),
  bestPick('Best Pick', 'star', 0xFF30D158),
  petMemory('Pet Memory', 'pets', 0xFF30D158),
  greatPortrait('Great Portrait', 'smile', 0xFF30D158),
  oldScreenshot('Old Screenshot', 'schedule', 0xFFFFD60A),
  blankOrFlat('Blank Frame', 'frame', 0xFFFFD60A),
  clearFaces('Clear Faces', 'face', 0xFF30D158),
  none('', '', 0xFF8E8E93);

  const CullBadge(this.defaultLabel, this.iconHint, this.accentArgb);

  final String defaultLabel;
  final String iconHint;
  final int accentArgb;

  String get dbValue => name;

  bool get isVisible => this != CullBadge.none;

  String labelFor({double? laplacianVar}) {
    if (this == CullBadge.blurry &&
        laplacianVar != null &&
        laplacianVar >= 30.0 &&
        laplacianVar <= 75.0) {
      return 'Soft Focus';
    }
    return defaultLabel;
  }

  static CullBadge fromDbValue(String value) {
    for (final badge in CullBadge.values) {
      if (badge.name == value) {
        return badge;
      }
    }
    return CullBadge.none;
  }
}
