import 'dart:math' as math;

import '../models/cull_badge.dart';
import '../models/tier2_signals.dart';
import 'exposure.dart';
import 'laplacian.dart';
import 'meme_detector.dart';

class ScoringInput {
  const ScoringInput({
    required this.laplacianVar,
    required this.meanLuma,
    required this.stdLuma,
    required this.isScreenshot,
    required this.albumName,
    required this.createdAt,
    required this.now,
    this.inBurst = false,
    this.isBurstBest = false,
    this.isDuplicate = false,
    this.inSemanticCluster = false,
    this.isSemanticClusterBest = false,
    this.faceCount = 0,
    this.eyesOpenProb,
    this.smileProb,
    this.ocrCategory = OcrCategory.none,
    this.sceneLabels = const <String>[],
    this.memeScore = 0.0,
    this.personalDelta = 0,
  });

  final double laplacianVar;
  final double meanLuma;
  final double stdLuma;
  final bool isScreenshot;
  final String albumName;
  final DateTime createdAt;
  final DateTime now;
  final bool inBurst;
  final bool isBurstBest;
  final bool isDuplicate;
  final bool inSemanticCluster;
  final bool isSemanticClusterBest;
  final int faceCount;
  final double? eyesOpenProb;
  final double? smileProb;
  final OcrCategory ocrCategory;
  final List<String> sceneLabels;
  final double memeScore;
  final int personalDelta;
}

class ScoringOutput {
  const ScoringOutput({
    required this.cullScore,
    required this.primaryBadge,
  });

  final int cullScore;
  final CullBadge primaryBadge;
}

abstract final class ScoringEngine {
  static const int heavyImageBytesThreshold = 8 * 1024 * 1024;
  static const int heavyVideoBytesThreshold = 50 * 1024 * 1024;

  static const Set<String> petLabels = <String>{
    'dog',
    'cat',
    'pet',
    'puppy',
    'kitten',
    'animal',
  };

  static const Set<String> scenicAndLifeMomentLabels = <String>{
    'sky',
    'sunset',
    'mountain',
    'beach',
    'nature',
    'flower',
    'forest',
    'waterfall',
    'smile',
    'family',
    'wedding',
    'birthday',
  };

  static bool isHeavyHitter({
    required int sizeBytes,
    required bool isVideo,
  }) {
    final threshold =
        isVideo ? heavyVideoBytesThreshold : heavyImageBytesThreshold;
    return sizeBytes > threshold;
  }

  static bool isScreenshotAlbum(String albumName) {
    return albumName.toLowerCase().contains('screenshot');
  }

  static bool shouldRunOcr({
    required String albumName,
    required double stdLuma,
  }) {
    final lower = albumName.toLowerCase();
    return lower.contains('screenshot') ||
        lower.contains('whatsapp') ||
        lower.contains('telegram') ||
        lower.contains('download') ||
        stdLuma < 35.0;
  }

  static bool isPetMemory(List<String> sceneLabels) {
    for (final raw in sceneLabels) {
      final label = raw.trim().toLowerCase();
      if (petLabels.contains(label)) {
        return true;
      }
    }
    return false;
  }

  static bool isScenicOrLifeMoment(List<String> sceneLabels) {
    for (final raw in sceneLabels) {
      final label = raw.trim().toLowerCase();
      if (scenicAndLifeMomentLabels.contains(label)) {
        return true;
      }
    }
    return false;
  }

  static ScoringOutput evaluate(ScoringInput input) {
    final exposure = ExposureMetrics(
      meanLuma: input.meanLuma,
      stdLuma: input.stdLuma,
    );

    final lowerAlbum = input.albumName.toLowerCase();
    final isScreenshot = input.isScreenshot || lowerAlbum.contains('screenshot');
    final isOldScreenshot =
        isScreenshot && input.now.difference(input.createdAt).inDays > 30;

    final wBlur = blurScoreWeight(
      input.laplacianVar,
      isScreenshot: isScreenshot,
    );
    final wExposure = exposureScoreWeight(
      exposure,
      isScreenshot: isScreenshot,
    );

    final int wBurstOrDup;
    if (input.isDuplicate) {
      wBurstOrDup = 40;
    } else if (input.inBurst) {
      wBurstOrDup = input.isBurstBest ? -25 : 30;
    } else {
      wBurstOrDup = 0;
    }

    final isWeakerLookalike =
        input.inSemanticCluster &&
        !input.isSemanticClusterBest &&
        !input.isDuplicate &&
        !(input.inBurst && !input.isBurstBest);
    final int wSemantic;
    if (input.inSemanticCluster) {
      wSemantic = input.isSemanticClusterBest ? -15 : 28;
    } else {
      wSemantic = 0;
    }

    final int wFolder;
    if (isScreenshot) {
      wFolder = isOldScreenshot ? 35 : 20;
    } else if (lowerAlbum.contains('whatsapp') ||
        lowerAlbum.contains('telegram')) {
      wFolder = 15;
    } else if (lowerAlbum.contains('download')) {
      wFolder = 10;
    } else {
      wFolder = 0;
    }

    var isGreatPortrait = false;
    var isClearFaces = false;
    var isEyesClosed = false;
    var wFace = 0;
    if (!isScreenshot && input.faceCount >= 1 && input.eyesOpenProb != null) {
      final eyes = input.eyesOpenProb!;
      final smile = input.smileProb ?? 0.0;
      if (eyes >= 0.65 && smile >= 0.50) {
        isGreatPortrait = true;
        wFace = -35;
      } else if (eyes >= 0.55) {
        isClearFaces = true;
        wFace = -20;
      } else if (eyes < 0.25) {
        isEyesClosed = true;
        wFace = 25;
      }
    }

    final isPet = isPetMemory(input.sceneLabels);
    final isScenic = isScenicOrLifeMoment(input.sceneLabels);
    final wScene = (isPet ? -25 : 0) + (isScenic ? -15 : 0);

    final isDocument = input.ocrCategory == OcrCategory.document;
    final effectiveMemeScore = isDocument ? 0.0 : input.memeScore;
    final isMemeOrForward =
        !isDocument && effectiveMemeScore >= MemeDetector.threshold;
    final wMeme = isMemeOrForward ? 32 : 0;

    final int wOcr = switch (input.ocrCategory) {
      OcrCategory.document => -35,
      OcrCategory.ephemeral => 30,
      OcrCategory.none => 0,
    };

    // Bounded personal adaptive delta [-25, +25].
    // HARD SAFETY RULE: personalDelta NEVER overrides possibleDocument.
    final clampedPersonalDelta = input.personalDelta.clamp(-25, 25);
    final effectivePersonalDelta =
        isDocument ? math.min(0, clampedPersonalDelta) : clampedPersonalDelta;

    final rawScore =
        50 +
        wBlur +
        wExposure +
        wBurstOrDup +
        wSemantic +
        wFolder +
        wFace +
        wScene +
        wMeme +
        wOcr +
        effectivePersonalDelta;
    final clampedScore = rawScore.clamp(0, 100);

    final badge = _resolveBadge(
      ocrCategory: input.ocrCategory,
      isDarkPocketShot: exposure.isDarkPocketShot,
      isOverexposed: exposure.isOverexposed,
      isDuplicate: input.isDuplicate,
      isBurstRunnerUp: input.inBurst && !input.isBurstBest,
      isWeakerLookalike: isWeakerLookalike,
      isEyesClosed: isEyesClosed,
      isMemeOrForward: isMemeOrForward,
      isBlurry: !isScreenshot && input.laplacianVar <= 75.0,
      isBestPick:
          (input.inBurst && input.isBurstBest) ||
          (input.inSemanticCluster && input.isSemanticClusterBest),
      isPetMemory: isPet,
      isGreatPortrait: isGreatPortrait,
      isOldScreenshot: isOldScreenshot,
      isBlankOrFlat: exposure.isBlankOrFlat(isScreenshot: isScreenshot),
      isClearFaces: isClearFaces,
    );

    return ScoringOutput(
      cullScore: clampedScore,
      primaryBadge: badge,
    );
  }

  static CullBadge _resolveBadge({
    required OcrCategory ocrCategory,
    required bool isDarkPocketShot,
    required bool isOverexposed,
    required bool isDuplicate,
    required bool isBurstRunnerUp,
    required bool isWeakerLookalike,
    required bool isEyesClosed,
    required bool isMemeOrForward,
    required bool isBlurry,
    required bool isBestPick,
    required bool isPetMemory,
    required bool isGreatPortrait,
    required bool isOldScreenshot,
    required bool isBlankOrFlat,
    required bool isClearFaces,
  }) {
    if (ocrCategory == OcrCategory.document) {
      return CullBadge.possibleDocument;
    }
    if (isDarkPocketShot) {
      return CullBadge.darkPocketShot;
    }
    if (isOverexposed) {
      return CullBadge.overexposed;
    }
    if (isDuplicate) {
      return CullBadge.duplicate;
    }
    if (isBurstRunnerUp) {
      return CullBadge.burstRunnerUp;
    }
    if (isWeakerLookalike) {
      return CullBadge.weakerLookalike;
    }
    if (isEyesClosed) {
      return CullBadge.eyesClosed;
    }
    if (ocrCategory == OcrCategory.ephemeral) {
      return CullBadge.tempScreenshot;
    }
    if (isMemeOrForward) {
      return CullBadge.memeOrForward;
    }
    if (isBlurry) {
      return CullBadge.blurry;
    }
    if (isBestPick) {
      return CullBadge.bestPick;
    }
    if (isPetMemory) {
      return CullBadge.petMemory;
    }
    if (isGreatPortrait) {
      return CullBadge.greatPortrait;
    }
    if (isOldScreenshot) {
      return CullBadge.oldScreenshot;
    }
    if (isBlankOrFlat) {
      return CullBadge.blankOrFlat;
    }
    if (isClearFaces) {
      return CullBadge.clearFaces;
    }
    return CullBadge.none;
  }
}
