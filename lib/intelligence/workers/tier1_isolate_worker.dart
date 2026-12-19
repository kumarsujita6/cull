import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../math/dhash.dart';
import '../math/exposure.dart';
import '../math/grayscale_image.dart';
import '../math/laplacian.dart';
import '../math/scoring_engine.dart';
import '../models/tier1_metrics.dart';

class Tier1WorkItem {
  const Tier1WorkItem({
    required this.mediaId,
    required this.thumbnailBytes,
    required this.sizeBytes,
    required this.isVideo,
    required this.albumName,
  });

  final String mediaId;
  final Uint8List thumbnailBytes;
  final int sizeBytes;
  final bool isVideo;
  final String albumName;
}

class Tier1WorkOutput {
  const Tier1WorkOutput({
    required this.mediaId,
    required this.metrics,
  });

  final String mediaId;
  final Tier1Metrics? metrics;
}

/// Executes Tier 1 thumbnail decoding and pure-Dart math inside a background isolate.
Future<List<Tier1WorkOutput>> runTier1BatchInIsolate(
  List<Tier1WorkItem> batch,
) {
  return Isolate.run<List<Tier1WorkOutput>>(
    () => computeTier1Batch(batch),
  );
}

List<Tier1WorkOutput> computeTier1Batch(List<Tier1WorkItem> batch) {
  final outputs = <Tier1WorkOutput>[];
  for (final item in batch) {
    try {
      final decoded = img.decodeImage(item.thumbnailBytes);
      if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
        outputs.add(Tier1WorkOutput(mediaId: item.mediaId, metrics: null));
        continue;
      }

      final gray = _toGrayscale256(decoded);
      final dHash = computeDHash(gray);
      final laplacianVar = computeLaplacianVariance(gray);
      final exposure = computeExposure(gray);
      final isScreenshot = ScoringEngine.isScreenshotAlbum(item.albumName);
      final isHeavyHitter = ScoringEngine.isHeavyHitter(
        sizeBytes: item.sizeBytes,
        isVideo: item.isVideo,
      );

      outputs.add(
        Tier1WorkOutput(
          mediaId: item.mediaId,
          metrics: Tier1Metrics(
            dHash: dHash,
            laplacianVar: laplacianVar,
            meanLuma: exposure.meanLuma,
            stdLuma: exposure.stdLuma,
            isScreenshot: isScreenshot,
            isHeavyHitter: isHeavyHitter,
          ),
        ),
      );
    } catch (_) {
      outputs.add(Tier1WorkOutput(mediaId: item.mediaId, metrics: null));
    }
  }
  return outputs;
}

GrayscaleImage _toGrayscale256(img.Image source) {
  var working = source;
  final maxSide = source.width > source.height ? source.width : source.height;
  if (maxSide > 256) {
    working = source.width >= source.height
        ? img.copyResize(source, width: 256)
        : img.copyResize(source, height: 256);
  }

  final width = working.width;
  final height = working.height;
  final pixels = Uint8List(width * height);
  var i = 0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final pixel = working.getPixel(x, y);
      final r = pixel.rNormalized * 255.0;
      final g = pixel.gNormalized * 255.0;
      final b = pixel.bNormalized * 255.0;
      pixels[i++] = (0.299 * r + 0.587 * g + 0.114 * b).round().clamp(0, 255);
    }
  }
  return GrayscaleImage(width: width, height: height, pixels: pixels);
}
