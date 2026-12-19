import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'vector_math.dart';

/// Pure-Dart 64-dimensional HSV color-grid + edge descriptor.
///
/// Serves as a deterministic, zero-crash fallback when native TFLite / LiteRT
/// cannot initialize on an unusual device or headless host.
abstract final class ColorGridDescriptor {
  static const int gridSize = 4;
  static const int dimensions = gridSize * gridSize * 4; // 64 dims

  /// Computes a deterministic 64-dim L2-normalized [Int8List] descriptor from
  /// encoded thumbnail bytes (JPEG/PNG/WebP).
  static Int8List? computeFromEncodedBytes(Uint8List imageBytes) {
    if (imageBytes.isEmpty) {
      return null;
    }
    final decoded = img.decodeImage(imageBytes);
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      return null;
    }
    final resized = img.copyResize(decoded, width: 32, height: 32);
    final rgb = Uint8List(32 * 32 * 3);
    var idx = 0;
    for (var y = 0; y < 32; y++) {
      for (var x = 0; x < 32; x++) {
        final pixel = resized.getPixel(x, y);
        rgb[idx++] = (pixel.rNormalized * 255.0).round().clamp(0, 255);
        rgb[idx++] = (pixel.gNormalized * 255.0).round().clamp(0, 255);
        rgb[idx++] = (pixel.bNormalized * 255.0).round().clamp(0, 255);
      }
    }
    return computeFromRgb(rgb: rgb, width: 32, height: 32);
  }

  /// Computes a deterministic 64-dim L2-normalized [Int8List] descriptor from
  /// contiguous row-major RGB bytes (`width * height * 3`).
  static Int8List computeFromRgb({
    required Uint8List rgb,
    required int width,
    required int height,
  }) {
    final features = Float32List(dimensions);
    if (width <= 0 || height <= 0 || rgb.length < width * height * 3) {
      return Int8List(dimensions);
    }

    // Center-aligned zero-mean descriptors discriminate visual layouts well.
    for (var gy = 0; gy < gridSize; gy++) {
      final y0 = (gy * height) ~/ gridSize;
      final y1 = math.max(y0 + 1, ((gy + 1) * height) ~/ gridSize);

      for (var gx = 0; gx < gridSize; gx++) {
        final x0 = (gx * width) ~/ gridSize;
        final x1 = math.max(x0 + 1, ((gx + 1) * width) ~/ gridSize);

        var sumH = 0.0;
        var sumS = 0.0;
        var sumV = 0.0;
        var sumEdge = 0.0;
        var count = 0;

        for (var y = y0; y < y1; y++) {
          for (var x = x0; x < x1; x++) {
            final base = (y * width + x) * 3;
            final r = rgb[base] / 255.0;
            final g = rgb[base + 1] / 255.0;
            final b = rgb[base + 2] / 255.0;

            final maxC = math.max(r, math.max(g, b));
            final minC = math.min(r, math.min(g, b));
            final delta = maxC - minC;

            double hue = 0.0;
            if (delta > 1e-6) {
              if (maxC == r) {
                hue = ((g - b) / delta) % 6.0;
              } else if (maxC == g) {
                hue = ((b - r) / delta) + 2.0;
              } else {
                hue = ((r - g) / delta) + 4.0;
              }
              hue /= 6.0;
              if (hue < 0.0) {
                hue += 1.0;
              }
            }
            final sat = maxC <= 1e-6 ? 0.0 : (delta / maxC);
            final val = maxC;

            // Simple horizontal + vertical luma gradient magnitude.
            final rightX = math.min(width - 1, x + 1);
            final downY = math.min(height - 1, y + 1);
            final rightBase = (y * width + rightX) * 3;
            final downBase = (downY * width + x) * 3;

            final lumaC = 0.299 * r + 0.587 * g + 0.114 * b;
            final lumaR = (0.299 * rgb[rightBase] +
                    0.587 * rgb[rightBase + 1] +
                    0.114 * rgb[rightBase + 2]) /
                255.0;
            final lumaD = (0.299 * rgb[downBase] +
                    0.587 * rgb[downBase + 1] +
                    0.114 * rgb[downBase + 2]) /
                255.0;

            final edge = ((lumaC - lumaR).abs() + (lumaC - lumaD).abs()) * 0.5;

            sumH += hue;
            sumS += sat;
            sumV += val;
            sumEdge += edge;
            count += 1;
          }
        }

        final cellOffset = (gy * gridSize + gx) * 4;
        if (count > 0) {
          features[cellOffset] = (sumH / count) - 0.5;
          features[cellOffset + 1] = (sumS / count) - 0.5;
          features[cellOffset + 2] = (sumV / count) - 0.5;
          features[cellOffset + 3] = (sumEdge / count) * 2.0;
        }
      }
    }

    return VectorMath.quantizeToInt8(VectorMath.l2Normalize(features));
  }
}
