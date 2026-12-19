import 'dart:typed_data';

/// Lightweight 8-bit grayscale image wrapper (0..255 luminance per pixel).
class GrayscaleImage {
  GrayscaleImage({
    required this.width,
    required this.height,
    required this.pixels,
  }) : assert(width > 0 && height > 0),
       assert(pixels.length == width * height);

  final int width;
  final int height;
  final Uint8List pixels;

  int pixelAt(int x, int y) => pixels[y * width + x];

  /// Resizes using box averaging when downscaling and bilinear interpolation otherwise.
  GrayscaleImage resize(int targetWidth, int targetHeight) {
    assert(targetWidth > 0 && targetHeight > 0);
    if (width == targetWidth && height == targetHeight) {
      return GrayscaleImage(
        width: width,
        height: height,
        pixels: Uint8List.fromList(pixels),
      );
    }

    final out = Uint8List(targetWidth * targetHeight);
    if (targetWidth <= width && targetHeight <= height) {
      final scaleX = width / targetWidth;
      final scaleY = height / targetHeight;
      for (var y = 0; y < targetHeight; y++) {
        final y0 = (y * scaleY).floor();
        final y1 = ((y + 1) * scaleY).ceil().clamp(y0 + 1, height);
        for (var x = 0; x < targetWidth; x++) {
          final x0 = (x * scaleX).floor();
          final x1 = ((x + 1) * scaleX).ceil().clamp(x0 + 1, width);
          var sum = 0;
          var count = 0;
          for (var sy = y0; sy < y1; sy++) {
            final rowOffset = sy * width;
            for (var sx = x0; sx < x1; sx++) {
              sum += pixels[rowOffset + sx];
              count += 1;
            }
          }
          out[y * targetWidth + x] = (sum / count).round().clamp(0, 255);
        }
      }
      return GrayscaleImage(
        width: targetWidth,
        height: targetHeight,
        pixels: out,
      );
    }

    final maxX = width - 1;
    final maxY = height - 1;
    for (var y = 0; y < targetHeight; y++) {
      final fy = targetHeight == 1 ? 0.0 : (y * maxY) / (targetHeight - 1);
      final y0 = fy.floor();
      final y1 = (y0 + 1).clamp(0, maxY);
      final wy = fy - y0;
      for (var x = 0; x < targetWidth; x++) {
        final fx = targetWidth == 1 ? 0.0 : (x * maxX) / (targetWidth - 1);
        final x0 = fx.floor();
        final x1 = (x0 + 1).clamp(0, maxX);
        final wx = fx - x0;

        final p00 = pixelAt(x0, y0);
        final p10 = pixelAt(x1, y0);
        final p01 = pixelAt(x0, y1);
        final p11 = pixelAt(x1, y1);
        final top = p00 + (p10 - p00) * wx;
        final bottom = p01 + (p11 - p01) * wx;
        out[y * targetWidth + x] = (top + (bottom - top) * wy).round().clamp(
          0,
          255,
        );
      }
    }
    return GrayscaleImage(
      width: targetWidth,
      height: targetHeight,
      pixels: out,
    );
  }
}
