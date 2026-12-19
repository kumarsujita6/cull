import 'dart:typed_data';

import 'grayscale_image.dart';

/// Computes population variance of a 3x3 Laplacian kernel over the center 60% crop.
double computeLaplacianVariance(GrayscaleImage image) {
  final marginX = (image.width * 0.2).floor();
  final marginY = (image.height * 0.2).floor();
  final startX = marginX;
  final endX = image.width - marginX;
  final startY = marginY;
  final endY = image.height - marginY;

  final cropWidth = endX - startX;
  final cropHeight = endY - startY;
  if (cropWidth < 3 || cropHeight < 3) {
    return 0.0;
  }

  final innerWidth = cropWidth - 2;
  final innerHeight = cropHeight - 2;
  final total = innerWidth * innerHeight;
  final responses = Float64List(total);

  var index = 0;
  var sum = 0.0;
  for (var y = startY + 1; y < endY - 1; y++) {
    final rowOffset = y * image.width;
    final upOffset = (y - 1) * image.width;
    final downOffset = (y + 1) * image.width;
    for (var x = startX + 1; x < endX - 1; x++) {
      final center = image.pixels[rowOffset + x];
      final laplacian =
          (image.pixels[rowOffset + x - 1] +
                  image.pixels[rowOffset + x + 1] +
                  image.pixels[upOffset + x] +
                  image.pixels[downOffset + x] -
                  4 * center)
              .toDouble();
      responses[index++] = laplacian;
      sum += laplacian;
    }
  }

  final mean = sum / total;
  var varianceSum = 0.0;
  for (var i = 0; i < total; i++) {
    final diff = responses[i] - mean;
    varianceSum += diff * diff;
  }
  return varianceSum / total;
}

/// Returns the blur score weight according to Phase 2 thresholds.
int blurScoreWeight(double laplacianVar, {required bool isScreenshot}) {
  if (isScreenshot) {
    return 0;
  }
  if (laplacianVar < 30.0) {
    return 35;
  }
  if (laplacianVar <= 75.0) {
    return 18;
  }
  if (laplacianVar <= 140.0) {
    return 0;
  }
  return -10;
}
