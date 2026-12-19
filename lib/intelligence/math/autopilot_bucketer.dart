import '../models/analysis_result.dart';
import '../models/autopilot_plan.dart';
import '../models/cull_badge.dart';
import '../models/tier2_signals.dart';
import 'scoring_engine.dart';

/// Pure-Dart planner that classifies analyzed photos into:
/// - Zone 1 (`safeClean`): Pre-checked high-confidence junk.
/// - Zone 2 (`smartSuggest`): Unchecked lookalikes, memes, blinks, old shots.
/// - Zone 3 (`protected`): Locked-safe documents, portraits, pets, best picks.
abstract final class AutopilotBucketer {
  static const int expiredTempDaysThreshold = 7;

  /// Classifies a single analyzed item into its authoritative [AiZone].
  static AiZone classifyZone({
    required AnalysisResult analysis,
    required DateTime createdAt,
    required DateTime now,
  }) {
    // 1. Zone 3 — Protected Vault ALWAYS wins first so nothing precious is pre-checked.
    final isProtected =
        analysis.ocrCategory == OcrCategory.document ||
        analysis.primaryBadge == CullBadge.possibleDocument ||
        analysis.primaryBadge == CullBadge.petMemory ||
        ScoringEngine.isPetMemory(analysis.sceneLabels) ||
        analysis.primaryBadge == CullBadge.greatPortrait ||
        analysis.primaryBadge == CullBadge.bestPick ||
        analysis.isBurstBest ||
        analysis.isClusterBest ||
        analysis.cullScore < 35;
    if (isProtected) {
      return AiZone.protected;
    }

    // 2. Zone 1 — Safe Auto-Clean (pre-checked by default).
    final isExpiredTempShot =
        analysis.primaryBadge == CullBadge.tempScreenshot &&
        now.difference(createdAt).inDays > expiredTempDaysThreshold;
    final isSafeClean =
        analysis.cullScore >= 90 ||
        analysis.primaryBadge == CullBadge.darkPocketShot ||
        analysis.primaryBadge == CullBadge.duplicate ||
        analysis.primaryBadge == CullBadge.burstRunnerUp ||
        isExpiredTempShot;
    if (isSafeClean) {
      return AiZone.safeClean;
    }

    // 3. Zone 2 — Smart Suggestions (unchecked by default).
    final isSmartSuggest =
        (analysis.cullScore >= 70 && analysis.cullScore <= 89) ||
        analysis.primaryBadge == CullBadge.weakerLookalike ||
        analysis.primaryBadge == CullBadge.memeOrForward ||
        analysis.primaryBadge == CullBadge.eyesClosed ||
        analysis.primaryBadge == CullBadge.oldScreenshot;
    if (isSmartSuggest) {
      return AiZone.smartSuggest;
    }

    return AiZone.protected;
  }

  /// Builds a deterministic [AutopilotPlan], strictly excluding [excludedIds]
  /// (already-kept, trashed, or staged media) from every zone and bucket.
  static AutopilotPlan build({
    required List<AutopilotItemRecord> records,
    required Set<String> excludedIds,
    required DateTime now,
  }) {
    final seen = <String>{};

    final duplicates = <AutopilotItemRecord>[];
    final blurryPocket = <AutopilotItemRecord>[];
    final expiredOtp = <AutopilotItemRecord>[];
    final burstRunnerUps = <AutopilotItemRecord>[];
    final highConfidenceOther = <AutopilotItemRecord>[];

    final weakerLookalikes = <AutopilotItemRecord>[];
    final memesForwards = <AutopilotItemRecord>[];
    final eyesClosed = <AutopilotItemRecord>[];
    final oldScreenshots = <AutopilotItemRecord>[];
    final smartOther = <AutopilotItemRecord>[];

    final protectedItems = <AutopilotItemRecord>[];
    var docCount = 0;
    var portraitCount = 0;
    var petCount = 0;
    var bestPickCount = 0;
    var otherProtectedCount = 0;
    var protectedBytes = 0;

    for (final record in records) {
      if (excludedIds.contains(record.id) || !seen.add(record.id)) {
        continue;
      }
      final analysis = record.analysis;
      final zone = classifyZone(
        analysis: analysis,
        createdAt: record.createdAt,
        now: now,
      );

      switch (zone) {
        case AiZone.protected:
          protectedItems.add(record);
          protectedBytes += record.sizeBytes;
          if (analysis.ocrCategory == OcrCategory.document ||
              analysis.primaryBadge == CullBadge.possibleDocument) {
            docCount += 1;
          } else if (analysis.primaryBadge == CullBadge.petMemory ||
              ScoringEngine.isPetMemory(analysis.sceneLabels)) {
            petCount += 1;
          } else if (analysis.primaryBadge == CullBadge.greatPortrait) {
            portraitCount += 1;
          } else if (analysis.primaryBadge == CullBadge.bestPick ||
              analysis.isBurstBest ||
              analysis.isClusterBest) {
            bestPickCount += 1;
          } else {
            otherProtectedCount += 1;
          }

        case AiZone.safeClean:
          switch (analysis.primaryBadge) {
            case CullBadge.duplicate:
              duplicates.add(record);
            case CullBadge.tempScreenshot:
              expiredOtp.add(record);
            case CullBadge.burstRunnerUp:
              burstRunnerUps.add(record);
            case CullBadge.darkPocketShot:
            case CullBadge.overexposed:
            case CullBadge.blurry:
            case CullBadge.blankOrFlat:
              blurryPocket.add(record);
            default:
              highConfidenceOther.add(record);
          }

        case AiZone.smartSuggest:
          switch (analysis.primaryBadge) {
            case CullBadge.weakerLookalike:
              weakerLookalikes.add(record);
            case CullBadge.memeOrForward:
              memesForwards.add(record);
            case CullBadge.eyesClosed:
              eyesClosed.add(record);
            case CullBadge.oldScreenshot:
              oldScreenshots.add(record);
            default:
              smartOther.add(record);
          }
      }
    }

    int sumBytes(List<AutopilotItemRecord> items) =>
        items.fold<int>(0, (sum, item) => sum + item.sizeBytes);

    int sortByScoreDesc(AutopilotItemRecord a, AutopilotItemRecord b) {
      final scoreCompare = b.analysis.cullScore.compareTo(a.analysis.cullScore);
      if (scoreCompare != 0) {
        return scoreCompare;
      }
      return b.createdAt.compareTo(a.createdAt);
    }

    AutopilotBucket? makeBucket({
      required String id,
      required String title,
      required String subtitle,
      required AiZone zone,
      required List<AutopilotItemRecord> items,
      String? badgeText,
    }) {
      if (items.isEmpty) {
        return null;
      }
      final sorted = List<AutopilotItemRecord>.of(items)..sort(sortByScoreDesc);
      return AutopilotBucket(
        id: id,
        title: title,
        subtitle: subtitle,
        zone: zone,
        items: sorted,
        totalBytes: sumBytes(sorted),
        badgeText: badgeText,
      );
    }

    final safeBuckets = <AutopilotBucket>[
      ?makeBucket(
        id: 'duplicates',
        title: 'Duplicates',
        subtitle: 'Exact & re-saved copies — primary stays safe',
        zone: AiZone.safeClean,
        items: duplicates,
      ),
      ?makeBucket(
        id: 'blurry_pocket',
        title: 'Blurry & Pocket Shots',
        subtitle: 'Out-of-focus, blank, dark & blown frames',
        zone: AiZone.safeClean,
        items: blurryPocket,
      ),
      ?makeBucket(
        id: 'expired_otp',
        title: 'Expired OTP / UPI',
        subtitle: 'Temporary receipts & codes older than 7 days',
        zone: AiZone.safeClean,
        items: expiredOtp,
      ),
      ?makeBucket(
        id: 'burst_runner_ups',
        title: 'Burst Runner-Ups',
        subtitle: 'Weaker burst shots — Best Pick stays safe',
        zone: AiZone.safeClean,
        items: burstRunnerUps,
        badgeText: 'Best Shot kept ✓',
      ),
      ?makeBucket(
        id: 'high_confidence_junk',
        title: 'High-Confidence Junk',
        subtitle: 'AI confidence 90–100',
        zone: AiZone.safeClean,
        items: highConfidenceOther,
      ),
    ];

    final smartBuckets = <AutopilotBucket>[
      ?makeBucket(
        id: 'weaker_lookalikes',
        title: 'Weaker Lookalike Angles',
        subtitle: 'Same scene from slightly different angles',
        zone: AiZone.smartSuggest,
        items: weakerLookalikes,
        badgeText: 'Best Shot kept ✓',
      ),
      ?makeBucket(
        id: 'memes_forwards',
        title: 'WhatsApp Memes & Forwards',
        subtitle: 'Forwarded graphics & greeting posters',
        zone: AiZone.smartSuggest,
        items: memesForwards,
      ),
      ?makeBucket(
        id: 'eyes_closed',
        title: 'Eyes Closed',
        subtitle: 'Portraits with blinked or closed eyes',
        zone: AiZone.smartSuggest,
        items: eyesClosed,
      ),
      ?makeBucket(
        id: 'old_screenshots',
        title: 'Old Screenshots',
        subtitle: 'Screenshots older than 30 days',
        zone: AiZone.smartSuggest,
        items: oldScreenshots,
      ),
      ?makeBucket(
        id: 'smart_clutter',
        title: 'Likely Clutter',
        subtitle: 'AI confidence 70–89',
        zone: AiZone.smartSuggest,
        items: smartOther,
      ),
    ];

    protectedItems.sort((a, b) => a.analysis.cullScore.compareTo(b.analysis.cullScore));

    return AutopilotPlan(
      safeAutoCleanBuckets: safeBuckets,
      smartSuggestionBuckets: smartBuckets,
      protectedSummary: ProtectedSummary(
        items: protectedItems,
        documentCount: docCount,
        portraitCount: portraitCount,
        petCount: petCount,
        bestPickCount: bestPickCount,
        otherProtectedCount: otherProtectedCount,
        totalBytes: protectedBytes,
      ),
    );
  }
}
