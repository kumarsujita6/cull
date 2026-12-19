import 'dart:typed_data';

import 'package:cull/intelligence/math/grayscale_image.dart';
import 'package:cull/intelligence/math/laplacian.dart';
import 'package:flutter_test/flutter_test.dart';

GrayscaleImage _buildCheckerboard(int size, {int low = 0, int high = 255}) {
  final pixels = Uint8List(size * size);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      pixels[y * size + x] = (x + y).isEven ? high : low;
    }
  }
  return GrayscaleImage(width: size, height: size, pixels: pixels);
}

GrayscaleImage _buildFlat(int size, int value) {
  final pixels = Uint8List(size * size)..fillRange(0, size * size, value);
  return GrayscaleImage(width: size, height: size, pixels: pixels);
}

void main() {
  group('computeLaplacianVariance', () {
    test('sharp checkerboard scores well above 140', () {
      final image = _buildCheckerboard(100);
      final variance = computeLaplacianVariance(image);
      expect(variance, greaterThan(140.0));
      expect(blurScoreWeight(variance, isScreenshot: false), -10);
    });

    test('flat smooth image scores below 30', () {
      final image = _buildFlat(100, 128);
      final variance = computeLaplacianVariance(image);
      expect(variance, lessThan(30.0));
      expect(blurScoreWeight(variance, isScreenshot: false), 35);
    });

    test('portrait-mode bokeh outer blur does not penalize sharp center 60%', () {
      const size = 100;
      final pixels = Uint8List(size * size)..fillRange(0, size * size, 120);
      // Fill ONLY the center 60% [20..80) with sharp checkerboard subject.
      for (var y = 20; y < 80; y++) {
        for (var x = 20; x < 80; x++) {
          pixels[y * size + x] = (x + y).isEven ? 250 : 10;
        }
      }
      final portrait = GrayscaleImage(width: size, height: size, pixels: pixels);
      final variance = computeLaplacianVariance(portrait);
      expect(variance, greaterThan(140.0));
    });

    test('outer sharp edges do not mask blurry center 60%', () {
      const size = 100;
      final pixels = Uint8List(size * size);
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          final inCenter = x >= 20 && x < 80 && y >= 20 && y < 80;
          pixels[y * size + x] = inCenter
              ? 128
              : ((x + y).isEven ? 255 : 0);
        }
      }
      final image = GrayscaleImage(width: size, height: size, pixels: pixels);
      expect(computeLaplacianVariance(image), lessThan(30.0));
    });

    test('screenshot skips blur penalty', () {
      expect(blurScoreWeight(5.0, isScreenshot: true), 0);
      expect(blurScoreWeight(200.0, isScreenshot: true), 0);
    });
  });
}
