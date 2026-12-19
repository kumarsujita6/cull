import 'package:cull/intelligence/math/autopilot_bucketer.dart';
import 'package:cull/intelligence/models/analysis_result.dart';
import 'package:cull/intelligence/models/autopilot_plan.dart';
import 'package:cull/intelligence/models/cull_badge.dart';
import 'package:cull/intelligence/models/tier2_signals.dart';
import 'package:flutter_test/flutter_test.dart';

AutopilotItemRecord _record({
  required String id,
  required int score,
  required CullBadge badge,
  DateTime? createdAt,
  int sizeBytes = 2 * 1024 * 1024,
  OcrCategory ocrCategory = OcrCategory.none,
  List<String> sceneLabels = const <String>[],
  bool isClusterBest = false,
  bool isBurstBest = false,
}) {
  final ts = createdAt ?? DateTime(2026, 12, 19);
  return AutopilotItemRecord(
    id: id,
    sizeBytes: sizeBytes,
    createdAt: ts,
    albumName: 'Camera',
    analysis: AnalysisResult(
      mediaId: id,
      modifiedAt: ts.millisecondsSinceEpoch,
      dHash: id.hashCode,
      laplacianVar: 120,
      meanLuma: 128,
      stdLuma: 40,
      cullScore: score,
      primaryBadge: badge,
      tierCompleted: 2,
      analyzedAt: ts.millisecondsSinceEpoch,
      ocrCategory: ocrCategory,
      sceneLabels: sceneLabels,
      isClusterBest: isClusterBest,
      isBurstBest: isBurstBest,
    ),
  );
}

void main() {
  final now = DateTime(2026, 12, 19);

  test('routes high junk -> safeClean (pre-checked), lookalikes/memes -> smartSuggest, memories -> protected, excluding kept IDs', () {
    final records = <AutopilotItemRecord>[
      _record(id: 'junk95', score: 95, badge: CullBadge.darkPocketShot),
      _record(id: 'dup1', score: 85, badge: CullBadge.duplicate),
      _record(
        id: 'old-otp',
        score: 82,
        badge: CullBadge.tempScreenshot,
        createdAt: now.subtract(const Duration(days: 10)),
      ),
      _record(id: 'weak1', score: 78, badge: CullBadge.weakerLookalike),
      _record(id: 'meme1', score: 84, badge: CullBadge.memeOrForward),
      _record(
        id: 'doc1',
        score: 92, // Even high score never unprotects possibleDocument!
        badge: CullBadge.possibleDocument,
        ocrCategory: OcrCategory.document,
      ),
      _record(
        id: 'pet1',
        score: 20,
        badge: CullBadge.petMemory,
        sceneLabels: const <String>['dog'],
      ),
      _record(id: 'portrait1', score: 15, badge: CullBadge.greatPortrait),
      _record(id: 'already-kept', score: 99, badge: CullBadge.darkPocketShot),
    ];

    final plan = AutopilotBucketer.build(
      records: records,
      excludedIds: const <String>{'already-kept'},
      now: now,
    );

    final safeIds = plan.safeCleanItems.map((e) => e.id).toSet();
    final smartIds = plan.smartSuggestionItems.map((e) => e.id).toSet();
    final protectedIds = plan.protectedSummary.items.map((e) => e.id).toSet();
    final defaultSelected = plan.defaultSelectedIds;

    expect(safeIds, <String>{'junk95', 'dup1', 'old-otp'});
    expect(defaultSelected, safeIds);
    expect(smartIds, <String>{'weak1', 'meme1'});
    expect(protectedIds, <String>{'doc1', 'pet1', 'portrait1'});

    // Unchecked by default in Smart Suggestions, never pre-checked in Protected.
    expect(defaultSelected, isNot(contains('weak1')));
    expect(defaultSelected, isNot(contains('meme1')));
    expect(defaultSelected, isNot(contains('doc1')));
    expect(defaultSelected, isNot(contains('pet1')));
    expect(defaultSelected, isNot(contains('portrait1')));

    // Already-kept IDs strictly excluded from EVERY zone.
    expect(safeIds, isNot(contains('already-kept')));
    expect(smartIds, isNot(contains('already-kept')));
    expect(protectedIds, isNot(contains('already-kept')));
  });
}
