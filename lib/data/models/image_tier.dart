/// Resolution tiers for Cull's isolated progressive image cache.
///
/// Strictly pure Dart so cache and sizing helpers stay unit-testable without
/// Flutter or platform bindings.
enum ImageTier {
  /// 256x256 (q75): filmstrip scrubber, 3-col grids, Trash Tray, Tier 1 AI math.
  micro(maxEntries: 80, defaultQuality: 75),

  /// 600x600 (q85): 2x2 Pop Grid tiles and Burst Showdown comparison cards.
  grid(maxEntries: 24, defaultQuality: 85),

  /// Orientation-aware HD preview (1440x2560 or 2560x1440, q92).
  preview(maxEntries: 10, defaultQuality: 92);

  const ImageTier({
    required this.maxEntries,
    required this.defaultQuality,
  });

  final int maxEntries;
  final int defaultQuality;
}
