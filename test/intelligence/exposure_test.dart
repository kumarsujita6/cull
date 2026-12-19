import 'dart:typed_data';

import 'package:cull/intelligence/math/exposure.dart';
import 'package:cull/intelligence/math/grayscale_image.dart';
import 'package:flutter_test/flutter_test.dart';

GrayscaleImage _solid(int value) {
  final pixels = Uint8List(100)..fillRange(0, 100, value);
  return GrayscaleImage(width: 10, height: 10, pixels: pixels);
}

void main() {
  group('exposure metrics & weights', () {
    test('detects dark pocket shot (+45)', () {
      final metrics = computeExposure(_solid(5));
      expect(metrics.isDarkPocketShot, isTrue);
      expect(exposureScoreWeight(metrics, isScreenshot: false), 45);
    });

    test('detects overexposed frame (+40)', () {
      final metrics = computeExposure(_solid(250));
      expect(metrics.isOverexposed, isTrue);
      expect(exposureScoreWeight(metrics, isScreenshot: false), 40);
    });

    test('detects flat gray non-screenshot (+25) and ignores screenshot', () {
      final metrics = computeExposure(_solid(128));
      expect(metrics.isDarkPocketShot, isFalse);
      expect(metrics.isOverexposed, isFalse);
      expect(metrics.isBlankOrFlat(isScreenshot: false), isTrue);
      expect(exposureScoreWeight(metrics, isScreenshot: false), 25);
      expect(exposureScoreWeight(metrics, isScreenshot: true), 0);
    });

    test('balanced high-contrast image returns weight 0', () {
      final pixels = Uint8List(100);
      for (var i = 0; i < 100; i++) {
        pixels[i] = i.isEven ? 60 : 200;
      }
      final metrics = computeExposure(
        GrayscaleImage(width: 10, height: 10, pixels: pixels),
      );
      expect(metrics.meanLuma, closeTo(130, 0.1));
      expect(metrics.stdLuma, greaterThan(50));
      expect(exposureScoreWeight(metrics, isScreenshot: false), 0);
    });
  });
}
