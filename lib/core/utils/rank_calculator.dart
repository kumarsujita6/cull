class StorageRank {
  const StorageRank({
    required this.name,
    required this.minBytes,
  });

  final String name;
  final int minBytes;
}

class RankProgress {
  const RankProgress({
    required this.currentRank,
    required this.nextRank,
    required this.totalFreedBytes,
    required this.progress,
    required this.bytesToNext,
  });

  final StorageRank currentRank;
  final StorageRank? nextRank;
  final int totalFreedBytes;
  final double progress;
  final int bytesToNext;

  bool get isMaxRank => nextRank == null;
}

abstract final class RankCalculator {
  static const int _mb = 1024 * 1024;
  static const int _gb = 1024 * _mb;

  static const List<StorageRank> tiers = <StorageRank>[
    StorageRank(name: 'Clutter Scout', minBytes: 0),
    StorageRank(name: 'Shutter Sifter', minBytes: 100 * _mb),
    StorageRank(name: 'Storage Sniper', minBytes: 500 * _mb),
    StorageRank(name: 'Byte Hunter', minBytes: 2 * _gb),
    StorageRank(name: 'Archive Architect', minBytes: 5 * _gb),
    StorageRank(name: 'Gallery Zen Master', minBytes: 15 * _gb),
  ];

  static RankProgress evaluate(int totalFreedBytes) {
    final safeBytes = totalFreedBytes < 0 ? 0 : totalFreedBytes;

    var currentIndex = 0;
    for (var i = 0; i < tiers.length; i++) {
      if (safeBytes >= tiers[i].minBytes) {
        currentIndex = i;
      } else {
        break;
      }
    }

    final current = tiers[currentIndex];
    final next = (currentIndex + 1 < tiers.length)
        ? tiers[currentIndex + 1]
        : null;

    if (next == null) {
      return RankProgress(
        currentRank: current,
        nextRank: null,
        totalFreedBytes: safeBytes,
        progress: 1.0,
        bytesToNext: 0,
      );
    }

    final span = next.minBytes - current.minBytes;
    final earned = safeBytes - current.minBytes;
    final ratio = span <= 0 ? 1.0 : (earned / span).clamp(0.0, 1.0);
    return RankProgress(
      currentRank: current,
      nextRank: next,
      totalFreedBytes: safeBytes,
      progress: ratio,
      bytesToNext: next.minBytes - safeBytes,
    );
  }
}
