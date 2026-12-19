import 'dart:math' as math;

import 'grayscale_image.dart';

class ExposureMetrics {
  const ExposureMetrics({
    required this.meanLuma,
    required this.stdLuma,
  });

  final double meanLuma;
  final double stdLuma;

  bool get isDarkPocketShot => meanLuma < 18.0 && stdLuma < 14.0;

  bool get isOverexposed => meanLuma > 238.0 && stdLuma < 14.0;

  bool isBlankOrFlat({required bool isScreenshot}) =>
      !isScreenshot && stdLuma < 10.0;
}

ExposureMetrics computeExposure(GrayscaleImage image) {
  final pixels = image.pixels;
  final total = pixels.length;
  if (total == 0) {
    return const ExposureMetrics(meanLuma: 0, stdLuma: 0);
  }

  var sum = 0.0;
  for (var i = 0; i < total; i++) {
    sum += pixels[i];
  }
  final mean = sum / total;

  var varianceSum = 0.0;
  for (var i = 0; i < total; i++) {
    final diff = pixels[i] - mean;
    varianceSum += diff * diff;
  }
  return ExposureMetrics(
    meanLuma: mean,
    stdLuma: math.sqrt(varianceSum / total),
  );
}

/// Applies the single highest matching exposure weight.
int exposureScoreWeight(
  ExposureMetrics metrics, {
  required bool isScreenshot,
}) {
  if (metrics.isDarkPocketShot) {
    return 45;
  }
  if (metrics.isOverexposed) {
    return 40;
  }
  if (metrics.isBlankOrFlat(isScreenshot: isScreenshot)) {
    return 25;
  }
  return 0;
}
