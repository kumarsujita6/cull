import 'dart:math' as math;

import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../../data/models/media_item.dart';
import '../../data/repositories/gallery_repository.dart';
import '../math/ocr_classifier.dart';
import '../math/scoring_engine.dart';
import '../models/tier2_signals.dart';

abstract class MlSignalProvider {
  Future<Tier2Signals> analyze(
    MediaItem item, {
    required double stdLuma,
  });

  Future<void> dispose();
}

class MlKitSignalProvider implements MlSignalProvider {
  MlKitSignalProvider(this._gallery);

  final GalleryRepository _gallery;

  FaceDetector? _faceDetector;
  TextRecognizer? _textRecognizer;
  bool _disposed = false;

  FaceDetector get _ensureFaceDetector {
    return _faceDetector ??= FaceDetector(
      options: FaceDetectorOptions(
        performanceMode: FaceDetectorMode.fast,
        enableClassification: true,
      ),
    );
  }

  TextRecognizer get _ensureTextRecognizer {
    return _textRecognizer ??= TextRecognizer(
      script: TextRecognitionScript.latin,
    );
  }

  @override
  Future<Tier2Signals> analyze(
    MediaItem item, {
    required double stdLuma,
  }) async {
    if (_disposed || item.isVideo) {
      return Tier2Signals.empty;
    }

    final isScreenshot = ScoringEngine.isScreenshotAlbum(item.albumName);
    final shouldRunOcr = ScoringEngine.shouldRunOcr(
      albumName: item.albumName,
      stdLuma: stdLuma,
    );
    final shouldRunFaces = !isScreenshot;

    if (!shouldRunFaces && !shouldRunOcr) {
      return Tier2Signals.empty;
    }

    try {
      final file = await _gallery.getMediaFile(item.id);
      if (_disposed || file == null || !file.existsSync()) {
        return Tier2Signals.empty;
      }

      final inputImage = InputImage.fromFilePath(file.path);

      var faceCount = 0;
      double? eyesOpenProb;
      double? smileProb;
      if (shouldRunFaces) {
        final faces = await _ensureFaceDetector.processImage(inputImage);
        faceCount = faces.length;
        if (faces.isNotEmpty) {
          final primary = _pickPrimaryFace(faces);
          eyesOpenProb = _extractEyesOpenProbability(primary);
          smileProb = primary.smilingProbability;
        }
      }

      var ocrCategory = OcrCategory.none;
      if (shouldRunOcr && !_disposed) {
        final recognized = await _ensureTextRecognizer.processImage(inputImage);
        ocrCategory = OcrClassifier.classify(recognized.text);
      }

      return Tier2Signals(
        faceCount: faceCount,
        eyesOpenProb: eyesOpenProb,
        smileProb: smileProb,
        ocrCategory: ocrCategory,
      );
    } catch (_) {
      return Tier2Signals.empty;
    }
  }

  static Face _pickPrimaryFace(List<Face> faces) {
    var best = faces.first;
    var bestArea = best.boundingBox.width * best.boundingBox.height;
    for (var i = 1; i < faces.length; i++) {
      final candidate = faces[i];
      final area = candidate.boundingBox.width * candidate.boundingBox.height;
      if (area > bestArea) {
        best = candidate;
        bestArea = area;
      }
    }
    return best;
  }

  static double? _extractEyesOpenProbability(Face face) {
    final left = face.leftEyeOpenProbability;
    final right = face.rightEyeOpenProbability;
    if (left != null && right != null) {
      return math.min(left, right);
    }
    return left ?? right;
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    final faceDetector = _faceDetector;
    _faceDetector = null;
    final textRecognizer = _textRecognizer;
    _textRecognizer = null;
    if (faceDetector != null) {
      await faceDetector.close();
    }
    if (textRecognizer != null) {
      await textRecognizer.close();
    }
  }
}
