class Tier1Metrics {
  const Tier1Metrics({
    required this.dHash,
    required this.laplacianVar,
    required this.meanLuma,
    required this.stdLuma,
    required this.isScreenshot,
    required this.isHeavyHitter,
  });

  final int dHash;
  final double laplacianVar;
  final double meanLuma;
  final double stdLuma;
  final bool isScreenshot;
  final bool isHeavyHitter;
}
