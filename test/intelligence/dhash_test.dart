import 'dart:typed_data';

import 'package:cull/intelligence/math/dhash.dart';
import 'package:cull/intelligence/math/grayscale_image.dart';
import 'package:flutter_test/flutter_test.dart';

GrayscaleImage _buildGradient(int offset, {bool invert = false}) {
  const width = 9;
  const height = 8;
  final pixels = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      // Strictly non-constant per row so inversion flips all 64 comparisons.
      final base = 30 + x * 12 + y * 5 + offset;
      final value = invert ? (255 - base) : base;
      pixels[y * width + x] = value.clamp(0, 255);
    }
  }
  return GrayscaleImage(width: width, height: height, pixels: pixels);
}

void main() {
  group('dHash & hammingDistance', () {
    test('identical images produce distance 0', () {
      final a = _buildGradient(0);
      final b = _buildGradient(0);
      expect(hammingDistance(computeDHash(a), computeDHash(b)), 0);
    });

    test('inverted gradient image produces distance 64', () {
      final normal = _buildGradient(0);
      final inverted = _buildGradient(0, invert: true);
      expect(hammingDistance(computeDHash(normal), computeDHash(inverted)), 64);
    });

    test('uniform brightness shift is invariant (distance 0)', () {
      final dark = _buildGradient(0);
      final bright = _buildGradient(60);
      expect(hammingDistance(computeDHash(dark), computeDHash(bright)), 0);
    });

    test('handles bit-63 signed 64-bit integer edge case safely', () {
      // In Dart VM, 0x8000000000000000 is negative (-9223372036854775808).
      const signBitOnly = -9223372036854775808;
      expect(hammingDistance(signBitOnly, 0), 1);
      expect(hammingDistance(signBitOnly, signBitOnly), 0);
      expect(hammingDistance(-1, 0), 64);
      expect(hammingDistance(signBitOnly, -1), 63);
    });
  });
}
