import 'dart:math' as math;

import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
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

  static const double imageLabelConfidenceThreshold = 0.65;
  static const int maxSceneLabels = 5;

  final GalleryRepository _gallery;

  FaceDetector? _faceDetector;
  TextRecognizer? _textRecognizer;
  ImageLabeler? _imageLabeler;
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

  ImageLabeler get _ensureImageLabeler {
    return _imageLabeler ??= ImageLabeler(
      options: ImageLabelerOptions(
        confidenceThreshold: imageLabelConfidenceThreshold,
      ),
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
      var ocrText = '';
      if (shouldRunOcr && !_disposed) {
        final recognized = await _ensureTextRecognizer.processImage(inputImage);
        ocrText = recognized.text;
        ocrCategory = OcrClassifier.classify(ocrText);
      }

      final sceneLabels = <String>[];
      if (!_disposed) {
        final labels = await _ensureImageLabeler.processImage(inputImage);
        labels.sort((a, b) => b.confidence.compareTo(a.confidence));
        for (final entry in labels) {
          final text = entry.label.trim().toLowerCase();
          if (text.isEmpty || sceneLabels.contains(text)) {
            continue;
          }
          sceneLabels.add(text);
          if (sceneLabels.length >= maxSceneLabels) {
            break;
          }
        }
      }

      return Tier2Signals(
        faceCount: faceCount,
        eyesOpenProb: eyesOpenProb,
        smileProb: smileProb,
        ocrCategory: ocrCategory,
        ocrText: ocrText,
        sceneLabels: sceneLabels,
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
    final imageLabeler = _imageLabeler;
    _imageLabeler = null;
    if (faceDetector != null) {
      await faceDetector.close();
    }
    if (textRecognizer != null) {
      await textRecognizer.close();
    }
    if (imageLabeler != null) {
      await imageLabeler.close();
    }
  }
}
