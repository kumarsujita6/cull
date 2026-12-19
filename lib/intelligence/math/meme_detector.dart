import 'dart:math' as math;

import '../models/tier2_signals.dart';

/// Pure-Dart Meme & WhatsApp Forward detector combining offline ML Kit scene
/// labels, transient OCR greeting phrases, and folder priors.
///
/// HARD SAFETY INVARIANT: Official documents (`ocrCategory == document`) ALWAYS
/// return `0.0` so the Anti-Regret Document Shield wins unconditionally.
abstract final class MemeDetector {
  static const double threshold = 0.65;

  static const Set<String> clutterLabels = <String>{
    'poster',
    'screenshot',
    'font',
    'text',
    'cartoon',
    'comics',
    'flyer',
    'banner',
    'advertisement',
    'meme',
    'logo',
    'graphic',
  };

  static const List<String> forwardPhrases = <String>[
    'good morning',
    'good night',
    'happy sunday',
    'share with',
    'forwarded',
    'subscribe',
    'follow us',
  ];

  /// Computes a clamped `[0.0, 1.0]` meme/forward confidence score.
  static double score({
    required List<String> sceneLabels,
    required String albumName,
    required OcrCategory ocrCategory,
    String ocrText = '',
  }) {
    // Anti-Regret Document Shield ALWAYS overrides meme detection.
    if (ocrCategory == OcrCategory.document) {
      return 0.0;
    }

    var total = 0.0;

    // 1. Offline scene clutter labels.
    var clutterHits = 0;
    for (final raw in sceneLabels) {
      final label = raw.trim().toLowerCase();
      if (label.isEmpty) {
        continue;
      }
      if (clutterLabels.contains(label) ||
          clutterLabels.any((token) => label.contains(token))) {
        clutterHits += 1;
      }
    }
    if (clutterHits >= 1) {
      total += 0.30;
    }
    if (clutterHits >= 2) {
      total += 0.20;
    }
    if (clutterHits >= 3) {
      total += math.min(0.10 * (clutterHits - 2), 0.15);
    }

    // 2. Folder priors (messengers, downloads, screenshots).
    final lowerAlbum = albumName.toLowerCase();
    if (lowerAlbum.contains('whatsapp') || lowerAlbum.contains('telegram')) {
      total += 0.25;
    } else if (lowerAlbum.contains('download')) {
      total += 0.20;
    } else if (lowerAlbum.contains('screenshot')) {
      total += 0.18;
    }

    // 3. Forwarded greeting / social overlay text phrases.
    final normalizedOcr = ocrText.trim().toLowerCase().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    if (normalizedOcr.isNotEmpty) {
      var phraseHits = 0;
      for (final phrase in forwardPhrases) {
        if (normalizedOcr.contains(phrase)) {
          phraseHits += 1;
        }
      }
      if (phraseHits >= 1) {
        total += 0.35;
      }
      if (phraseHits >= 2) {
        total += 0.15;
      }
    }

    return total.clamp(0.0, 1.0);
  }
}
