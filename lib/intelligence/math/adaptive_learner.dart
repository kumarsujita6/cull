import 'dart:math' as math;

import '../models/cull_badge.dart';
import '../models/preference_weight.dart';
import '../models/tier2_signals.dart';

/// Human-readable insight entry surfaced in Settings -> Personal AI Insights.
class PreferenceInsight {
  const PreferenceInsight({
    required this.featureKey,
    required this.label,
    required this.weight,
    required this.rescues,
    required this.manualTrashes,
  });

  final String featureKey;
  final String label;
  final double weight;
  final int rescues;
  final int manualTrashes;
}

class LearnedPreferencesSummary {
  const LearnedPreferencesSummary({
    required this.protectedTraits,
    required this.cleanedTraits,
    required this.totalSignals,
  });

  static const LearnedPreferencesSummary empty = LearnedPreferencesSummary(
    protectedTraits: <PreferenceInsight>[],
    cleanedTraits: <PreferenceInsight>[],
    totalSignals: 0,
  );

  final List<PreferenceInsight> protectedTraits;
  final List<PreferenceInsight> cleanedTraits;
  final int totalSignals;

  bool get isEmpty => protectedTraits.isEmpty && cleanedTraits.isEmpty;
}

/// Pure-Dart on-device personal preference learner.
///
/// Updates bounded weights `[-25.0, +25.0]` for scene labels, primary badges,
/// and folder categories when users rescue AI suggestions or manually trash
/// neutral/keeper photos.
abstract final class AdaptiveLearner {
  static const double minWeight = -25.0;
  static const double maxWeight = 25.0;

  static const double rescueDelta = -3.0;
  static const double manualTrashDelta = 2.5;

  static const int rescueKeepScoreThreshold = 65;
  static const int manualTrashScoreThreshold = 45;

  /// Extracts normalized learning keys:
  /// - Up to top 2 scene labels (`label:<name>`)
  /// - Primary badge (`badge:<name>`, omitted for `none`)
  /// - Folder category (`folder:<cat>`)
  static List<String> extractFeatureKeys({
    required List<String> sceneLabels,
    required CullBadge primaryBadge,
    required String albumName,
  }) {
    final keys = <String>[];
    final seen = <String>{};

    var addedLabels = 0;
    for (final raw in sceneLabels) {
      if (addedLabels >= 2) {
        break;
      }
      final normalized = raw.trim().toLowerCase();
      if (normalized.isEmpty) {
        continue;
      }
      final key = 'label:$normalized';
      if (seen.add(key)) {
        keys.add(key);
        addedLabels += 1;
      }
    }

    if (primaryBadge != CullBadge.none) {
      final badgeKey = 'badge:${primaryBadge.name}';
      if (seen.add(badgeKey)) {
        keys.add(badgeKey);
      }
    }

    final folderKey = 'folder:${classifyFolderCategory(albumName)}';
    if (seen.add(folderKey)) {
      keys.add(folderKey);
    }

    return keys;
  }

  static String classifyFolderCategory(String albumName) {
    final lower = albumName.toLowerCase();
    if (lower.contains('screenshot')) {
      return 'screenshots';
    }
    if (lower.contains('whatsapp')) {
      return 'whatsapp';
    }
    if (lower.contains('telegram')) {
      return 'telegram';
    }
    if (lower.contains('download')) {
      return 'downloads';
    }
    if (lower.contains('camera') || lower.contains('dcim')) {
      return 'camera';
    }
    return 'other';
  }

  static bool shouldRecordKeepAsRescue({
    required bool fromAutopilotRescue,
    required int cullScore,
  }) {
    return fromAutopilotRescue || cullScore >= rescueKeepScoreThreshold;
  }

  static bool shouldRecordManualTrash({
    required int cullScore,
    required OcrCategory ocrCategory,
  }) {
    // Never teach the model to penalize official documents.
    if (ocrCategory == OcrCategory.document) {
      return false;
    }
    return cullScore <= manualTrashScoreThreshold;
  }

  /// Applies a rescue (`-3.0`) or manual trash (`+2.5`) feedback step and
  /// returns updated [PreferenceWeight] rows ready for SQLite upsert.
  static List<PreferenceWeight> applyFeedback({
    required Map<String, PreferenceWeight> existingWeights,
    required List<String> featureKeys,
    required bool isRescue,
    required int nowMs,
  }) {
    final delta = isRescue ? rescueDelta : manualTrashDelta;
    final updates = <PreferenceWeight>[];
    final seen = <String>{};

    for (final key in featureKeys) {
      if (key.isEmpty || !seen.add(key)) {
        continue;
      }
      final current = existingWeights[key];
      final nextWeight = ((current?.weight ?? 0.0) + delta).clamp(
        minWeight,
        maxWeight,
      );
      updates.add(
        PreferenceWeight(
          featureKey: key,
          weight: nextWeight,
          rescues: (current?.rescues ?? 0) + (isRescue ? 1 : 0),
          manualTrashes: (current?.manualTrashes ?? 0) + (isRescue ? 0 : 1),
          updatedAt: nowMs,
        ),
      );
    }

    return updates;
  }

  /// Sums active feature weights and clamps the personal score delta to `[-25, +25]`.
  static int computePersonalDelta({
    required Map<String, PreferenceWeight> weightsByKey,
    required List<String> featureKeys,
  }) {
    if (weightsByKey.isEmpty || featureKeys.isEmpty) {
      return 0;
    }
    var sum = 0.0;
    final seen = <String>{};
    for (final key in featureKeys) {
      if (!seen.add(key)) {
        continue;
      }
      final entry = weightsByKey[key];
      if (entry != null) {
        sum += entry.weight;
      }
    }
    return sum.round().clamp(-25, 25);
  }

  /// Summarizes strongest learned preferences for the Settings UI.
  static LearnedPreferencesSummary summarizeLearnedPreferences(
    Iterable<PreferenceWeight> weights, {
    int maxPerSide = 4,
  }) {
    final protected = <PreferenceInsight>[];
    final cleaned = <PreferenceInsight>[];
    var totalSignals = 0;

    for (final entry in weights) {
      totalSignals += entry.rescues + entry.manualTrashes;
      if (entry.weight <= -1.0) {
        protected.add(
          PreferenceInsight(
            featureKey: entry.featureKey,
            label: formatFeatureLabel(entry.featureKey),
            weight: entry.weight,
            rescues: entry.rescues,
            manualTrashes: entry.manualTrashes,
          ),
        );
      } else if (entry.weight >= 1.0) {
        cleaned.add(
          PreferenceInsight(
            featureKey: entry.featureKey,
            label: formatFeatureLabel(entry.featureKey),
            weight: entry.weight,
            rescues: entry.rescues,
            manualTrashes: entry.manualTrashes,
          ),
        );
      }
    }

    protected.sort((a, b) => a.weight.compareTo(b.weight));
    cleaned.sort((a, b) => b.weight.compareTo(a.weight));

    return LearnedPreferencesSummary(
      protectedTraits: protected
          .take(math.max(0, maxPerSide))
          .toList(growable: false),
      cleanedTraits: cleaned
          .take(math.max(0, maxPerSide))
          .toList(growable: false),
      totalSignals: totalSignals,
    );
  }

  static String formatFeatureLabel(String featureKey) {
    final separator = featureKey.indexOf(':');
    if (separator <= 0 || separator >= featureKey.length - 1) {
      return featureKey;
    }
    final prefix = featureKey.substring(0, separator);
    final rawValue = featureKey.substring(separator + 1);
    return switch (prefix) {
      'label' => '${_titleCase(rawValue)} photos',
      'badge' => CullBadge.fromDbValue(rawValue).defaultLabel.isNotEmpty
          ? CullBadge.fromDbValue(rawValue).defaultLabel
          : _titleCase(rawValue),
      'folder' => switch (rawValue) {
        'screenshots' => 'Screenshots',
        'whatsapp' => 'WhatsApp',
        'telegram' => 'Telegram',
        'downloads' => 'Downloads',
        'camera' => 'Camera',
        _ => 'Other folders',
      },
      _ => _titleCase(rawValue),
    };
  }

  static String _titleCase(String input) {
    if (input.isEmpty) {
      return input;
    }
    return input
        .split(RegExp(r'[_\s-]+'))
        .where((part) => part.isNotEmpty)
        .map((part) => part[0].toUpperCase() + part.substring(1))
        .join(' ');
  }
}
