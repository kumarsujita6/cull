import 'analysis_result.dart';
import 'tier2_signals.dart';

/// Pure-Dart input record decoupling Auto-Pilot bucketing from Flutter models.
class AutopilotItemRecord {
  const AutopilotItemRecord({
    required this.id,
    required this.sizeBytes,
    required this.createdAt,
    required this.albumName,
    required this.analysis,
    this.isVideo = false,
  });

  final String id;
  final int sizeBytes;
  final DateTime createdAt;
  final String albumName;
  final AnalysisResult analysis;
  final bool isVideo;
}

/// Reason-grouped card inside Zone 1 (Safe Auto-Clean) or Zone 2 (Smart Suggestions).
class AutopilotBucket {
  const AutopilotBucket({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.zone,
    required this.items,
    required this.totalBytes,
    this.badgeText,
  });

  final String id;
  final String title;
  final String subtitle;
  final AiZone zone;
  final List<AutopilotItemRecord> items;
  final int totalBytes;
  final String? badgeText;

  int get count => items.length;

  List<String> get itemIds =>
      items.map((item) => item.id).toList(growable: false);
}

/// Summary of AI-shielded memories displayed in Zone 3 (Protected Vault).
class ProtectedSummary {
  const ProtectedSummary({
    required this.items,
    required this.documentCount,
    required this.portraitCount,
    required this.petCount,
    required this.bestPickCount,
    required this.otherProtectedCount,
    required this.totalBytes,
  });

  static const ProtectedSummary empty = ProtectedSummary(
    items: <AutopilotItemRecord>[],
    documentCount: 0,
    portraitCount: 0,
    petCount: 0,
    bestPickCount: 0,
    otherProtectedCount: 0,
    totalBytes: 0,
  );

  final List<AutopilotItemRecord> items;
  final int documentCount;
  final int portraitCount;
  final int petCount;
  final int bestPickCount;
  final int otherProtectedCount;
  final int totalBytes;

  int get totalCount => items.length;
}

/// Complete immutable Auto-Pilot cleanup plan generated purely on-device.
class AutopilotPlan {
  const AutopilotPlan({
    required this.safeAutoCleanBuckets,
    required this.smartSuggestionBuckets,
    required this.protectedSummary,
  });

  static const AutopilotPlan empty = AutopilotPlan(
    safeAutoCleanBuckets: <AutopilotBucket>[],
    smartSuggestionBuckets: <AutopilotBucket>[],
    protectedSummary: ProtectedSummary.empty,
  );

  final List<AutopilotBucket> safeAutoCleanBuckets;
  final List<AutopilotBucket> smartSuggestionBuckets;
  final ProtectedSummary protectedSummary;

  List<AutopilotItemRecord> get safeCleanItems => <AutopilotItemRecord>[
    for (final bucket in safeAutoCleanBuckets) ...bucket.items,
  ];

  List<AutopilotItemRecord> get smartSuggestionItems => <AutopilotItemRecord>[
    for (final bucket in smartSuggestionBuckets) ...bucket.items,
  ];

  int get safeCleanCount =>
      safeAutoCleanBuckets.fold<int>(0, (sum, b) => sum + b.count);

  int get safeCleanBytes =>
      safeAutoCleanBuckets.fold<int>(0, (sum, b) => sum + b.totalBytes);

  int get smartSuggestionCount =>
      smartSuggestionBuckets.fold<int>(0, (sum, b) => sum + b.count);

  int get smartSuggestionBytes =>
      smartSuggestionBuckets.fold<int>(0, (sum, b) => sum + b.totalBytes);

  int get totalActionableCount => safeCleanCount + smartSuggestionCount;

  int get totalActionableBytes => safeCleanBytes + smartSuggestionBytes;

  /// Zone 1 (Safe Auto-Clean) IDs pre-checked by default for 1-tap cleanup.
  Set<String> get defaultSelectedIds => <String>{
    for (final bucket in safeAutoCleanBuckets)
      for (final item in bucket.items) item.id,
  };
}
