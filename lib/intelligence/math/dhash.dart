import 'grayscale_image.dart';

/// Computes a 64-bit horizontal difference hash (9x8 grayscale grid).
int computeDHash(GrayscaleImage image) {
  final small = image.resize(9, 8);
  var hash = 0;
  for (var y = 0; y < 8; y++) {
    for (var x = 0; x < 8; x++) {
      final left = small.pixelAt(x, y);
      final right = small.pixelAt(x + 1, y);
      hash = (hash << 1) | (left > right ? 1 : 0);
    }
  }
  return hash;
}

/// Computes Hamming distance (0..64) between two 64-bit signed Dart ints safely.
int hammingDistance(int a, int b) {
  var xor = a ^ b;
  var count = 0;
  while (xor != 0) {
    count += xor & 1;
    xor = xor >>> 1;
  }
  return count;
}
