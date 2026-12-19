import 'dart:typed_data';

import '../math/vector_math.dart';
import 'cull_badge.dart';
import 'tier2_signals.dart';

class AnalysisResult {
  const AnalysisResult({
    required this.mediaId,
    required this.modifiedAt,
    required this.dHash,
    required this.laplacianVar,
    required this.meanLuma,
    required this.stdLuma,
    required this.cullScore,
    required this.primaryBadge,
    required this.tierCompleted,
    required this.analyzedAt,
    this.burstGroupId,
    this.isBurstBest = false,
    this.isDuplicate = false,
    this.duplicateGroupId,
    this.duplicateCopyIndex = 0,
    this.duplicateCopyCount = 0,
    this.isHeavyHitter = false,
    this.faceCount = 0,
    this.eyesOpenProb,
    this.smileProb,
    this.ocrCategory = OcrCategory.none,
    this.embeddingVec,
    this.semanticClusterId,
    this.isClusterBest = false,
    this.clusterBestMediaId,
    this.sceneLabels = const <String>[],
    this.memeScore = 0.0,
    this.personalDelta = 0,
    this.aiZone,
  });

  final String mediaId;
  final int modifiedAt;
  final int dHash;
  final double laplacianVar;
  final double meanLuma;
  final double stdLuma;
  final String? burstGroupId;
  final bool isBurstBest;
  final bool isDuplicate;

  /// In-memory duplicate cluster metadata for transparent "Copy X/Y" badges.
  final String? duplicateGroupId;
  final int duplicateCopyIndex;
  final int duplicateCopyCount;
  final bool isHeavyHitter;
  final int faceCount;
  final double? eyesOpenProb;
  final double? smileProb;
  final OcrCategory ocrCategory;
  final int cullScore;
  final CullBadge primaryBadge;
  final int tierCompleted;
  final int analyzedAt;

  // Phase 4 neural & adaptive fields (SQLite v4).
  final Int8List? embeddingVec;
  final String? semanticClusterId;
  final bool isClusterBest;
  final String? clusterBestMediaId;
  final List<String> sceneLabels;
  final double memeScore;
  final int personalDelta;
  final AiZone? aiZone;

  bool get isWeakerLookalike =>
      semanticClusterId != null && semanticClusterId!.isNotEmpty && !isClusterBest;

  CullScoreTier get scoreTier => CullScoreTier.fromScore(cullScore);

  String get badgeLabel {
    if (primaryBadge == CullBadge.duplicate &&
        duplicateCopyCount >= 2 &&
        duplicateCopyIndex >= 2) {
      return 'Duplicate · Copy $duplicateCopyIndex/$duplicateCopyCount';
    }
    return primaryBadge.labelFor(laplacianVar: laplacianVar);
  }

  bool get shouldDisplayPill =>
      primaryBadge.isVisible ||
      scoreTier == CullScoreTier.highJunk ||
      scoreTier == CullScoreTier.strongKeeper;

  bool get isHighConfidenceJunk => cullScore >= 80;

  AnalysisResult copyWith({
    int? modifiedAt,
    int? dHash,
    double? laplacianVar,
    double? meanLuma,
    double? stdLuma,
    String? burstGroupId,
    bool clearBurstGroupId = false,
    bool? isBurstBest,
    bool? isDuplicate,
    String? duplicateGroupId,
    bool clearDuplicateGroupId = false,
    int? duplicateCopyIndex,
    int? duplicateCopyCount,
    bool? isHeavyHitter,
    int? faceCount,
    double? eyesOpenProb,
    bool clearEyesOpenProb = false,
    double? smileProb,
    bool clearSmileProb = false,
    OcrCategory? ocrCategory,
    int? cullScore,
    CullBadge? primaryBadge,
    int? tierCompleted,
    int? analyzedAt,
    Int8List? embeddingVec,
    bool clearEmbeddingVec = false,
    String? semanticClusterId,
    bool clearSemanticClusterId = false,
    bool? isClusterBest,
    String? clusterBestMediaId,
    bool clearClusterBestMediaId = false,
    List<String>? sceneLabels,
    double? memeScore,
    int? personalDelta,
    AiZone? aiZone,
    bool clearAiZone = false,
  }) {
    return AnalysisResult(
      mediaId: mediaId,
      modifiedAt: modifiedAt ?? this.modifiedAt,
      dHash: dHash ?? this.dHash,
      laplacianVar: laplacianVar ?? this.laplacianVar,
      meanLuma: meanLuma ?? this.meanLuma,
      stdLuma: stdLuma ?? this.stdLuma,
      burstGroupId:
          clearBurstGroupId ? null : (burstGroupId ?? this.burstGroupId),
      isBurstBest: isBurstBest ?? this.isBurstBest,
      isDuplicate: isDuplicate ?? this.isDuplicate,
      duplicateGroupId: clearDuplicateGroupId
          ? null
          : (duplicateGroupId ?? this.duplicateGroupId),
      duplicateCopyIndex: duplicateCopyIndex ?? this.duplicateCopyIndex,
      duplicateCopyCount: duplicateCopyCount ?? this.duplicateCopyCount,
      isHeavyHitter: isHeavyHitter ?? this.isHeavyHitter,
      faceCount: faceCount ?? this.faceCount,
      eyesOpenProb:
          clearEyesOpenProb ? null : (eyesOpenProb ?? this.eyesOpenProb),
      smileProb: clearSmileProb ? null : (smileProb ?? this.smileProb),
      ocrCategory: ocrCategory ?? this.ocrCategory,
      cullScore: cullScore ?? this.cullScore,
      primaryBadge: primaryBadge ?? this.primaryBadge,
      tierCompleted: tierCompleted ?? this.tierCompleted,
      analyzedAt: analyzedAt ?? this.analyzedAt,
      embeddingVec:
          clearEmbeddingVec ? null : (embeddingVec ?? this.embeddingVec),
      semanticClusterId: clearSemanticClusterId
          ? null
          : (semanticClusterId ?? this.semanticClusterId),
      isClusterBest: isClusterBest ?? this.isClusterBest,
      clusterBestMediaId: clearClusterBestMediaId
          ? null
          : (clusterBestMediaId ?? this.clusterBestMediaId),
      sceneLabels: sceneLabels ?? this.sceneLabels,
      memeScore: memeScore ?? this.memeScore,
      personalDelta: personalDelta ?? this.personalDelta,
      aiZone: clearAiZone ? null : (aiZone ?? this.aiZone),
    );
  }

  Map<String, Object?> toMap() {
    final labelsText = sceneLabels.isEmpty ? null : sceneLabels.join(',');
    return <String, Object?>{
      'media_id': mediaId,
      'modified_at': modifiedAt,
      'dhash': dHash,
      'laplacian_var': laplacianVar,
      'mean_luma': meanLuma,
      'std_luma': stdLuma,
      'burst_group_id': burstGroupId,
      'is_burst_best': isBurstBest ? 1 : 0,
      'is_duplicate': isDuplicate ? 1 : 0,
      'is_heavy_hitter': isHeavyHitter ? 1 : 0,
      'face_count': faceCount,
      'eyes_open_prob': eyesOpenProb,
      'smile_prob': smileProb,
      'ocr_category': ocrCategory.dbValue,
      'cull_score': cullScore,
      'primary_badge': primaryBadge.dbValue,
      'tier_completed': tierCompleted,
      'analyzed_at': analyzedAt,
      'embedding_vec':
          embeddingVec != null ? VectorMath.int8ToBytes(embeddingVec!) : null,
      'semantic_cluster_id': semanticClusterId,
      'is_cluster_best': isClusterBest ? 1 : 0,
      'cluster_best_media_id': clusterBestMediaId,
      'scene_labels': labelsText,
      'meme_score': memeScore,
      'personal_delta': personalDelta,
      'ai_zone': aiZone?.dbValue,
    };
  }

  factory AnalysisResult.fromMap(Map<String, Object?> map) {
    final rawVec = map['embedding_vec'];
    Uint8List? vecBytes;
    if (rawVec is Uint8List) {
      vecBytes = rawVec;
    } else if (rawVec is List<int>) {
      vecBytes = Uint8List.fromList(rawVec);
    }

    final rawLabels = map['scene_labels'] as String?;
    final parsedLabels = (rawLabels == null || rawLabels.trim().isEmpty)
        ? const <String>[]
        : rawLabels
            .split(',')
            .map((e) => e.trim().toLowerCase())
            .where((e) => e.isNotEmpty)
            .toList(growable: false);

    return AnalysisResult(
      mediaId: map['media_id']! as String,
      modifiedAt: (map['modified_at']! as num).toInt(),
      dHash: (map['dhash']! as num).toInt(),
      laplacianVar: (map['laplacian_var']! as num).toDouble(),
      meanLuma: (map['mean_luma']! as num).toDouble(),
      stdLuma: (map['std_luma']! as num).toDouble(),
      burstGroupId: map['burst_group_id'] as String?,
      isBurstBest: ((map['is_burst_best'] as num?)?.toInt() ?? 0) == 1,
      isDuplicate: ((map['is_duplicate'] as num?)?.toInt() ?? 0) == 1,
      isHeavyHitter: ((map['is_heavy_hitter'] as num?)?.toInt() ?? 0) == 1,
      faceCount: (map['face_count'] as num?)?.toInt() ?? 0,
      eyesOpenProb: (map['eyes_open_prob'] as num?)?.toDouble(),
      smileProb: (map['smile_prob'] as num?)?.toDouble(),
      ocrCategory: OcrCategory.fromDbValue(
        (map['ocr_category'] as String?) ?? 'none',
      ),
      cullScore: (map['cull_score']! as num).toInt(),
      primaryBadge: CullBadge.fromDbValue(
        (map['primary_badge'] as String?) ?? 'none',
      ),
      tierCompleted: (map['tier_completed'] as num?)?.toInt() ?? 1,
      analyzedAt: (map['analyzed_at']! as num).toInt(),
      embeddingVec: VectorMath.bytesToInt8(vecBytes),
      semanticClusterId: map['semantic_cluster_id'] as String?,
      isClusterBest: ((map['is_cluster_best'] as num?)?.toInt() ?? 0) == 1,
      clusterBestMediaId: map['cluster_best_media_id'] as String?,
      sceneLabels: parsedLabels,
      memeScore: (map['meme_score'] as num?)?.toDouble() ?? 0.0,
      personalDelta: (map['personal_delta'] as num?)?.toInt() ?? 0,
      aiZone: AiZone.fromDbValue(map['ai_zone'] as String?),
    );
  }

  static bool _int8Equals(Int8List? a, Int8List? b) {
    if (identical(a, b)) {
      return true;
    }
    if (a == null || b == null || a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (identical(a, b)) {
      return true;
    }
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is AnalysisResult &&
        other.mediaId == mediaId &&
        other.modifiedAt == modifiedAt &&
        other.dHash == dHash &&
        other.laplacianVar == laplacianVar &&
        other.meanLuma == meanLuma &&
        other.stdLuma == stdLuma &&
        other.burstGroupId == burstGroupId &&
        other.isBurstBest == isBurstBest &&
        other.isDuplicate == isDuplicate &&
        other.duplicateGroupId == duplicateGroupId &&
        other.duplicateCopyIndex == duplicateCopyIndex &&
        other.duplicateCopyCount == duplicateCopyCount &&
        other.isHeavyHitter == isHeavyHitter &&
        other.faceCount == faceCount &&
        other.eyesOpenProb == eyesOpenProb &&
        other.smileProb == smileProb &&
        other.ocrCategory == ocrCategory &&
        other.cullScore == cullScore &&
        other.primaryBadge == primaryBadge &&
        other.tierCompleted == tierCompleted &&
        other.analyzedAt == analyzedAt &&
        _int8Equals(other.embeddingVec, embeddingVec) &&
        other.semanticClusterId == semanticClusterId &&
        other.isClusterBest == isClusterBest &&
        other.clusterBestMediaId == clusterBestMediaId &&
        _listEquals(other.sceneLabels, sceneLabels) &&
        other.memeScore == memeScore &&
        other.personalDelta == personalDelta &&
        other.aiZone == aiZone;
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
    mediaId,
    modifiedAt,
    dHash,
    laplacianVar,
    meanLuma,
    stdLuma,
    burstGroupId,
    isBurstBest,
    isDuplicate,
    duplicateGroupId,
    duplicateCopyIndex,
    duplicateCopyCount,
    isHeavyHitter,
    faceCount,
    eyesOpenProb,
    smileProb,
    ocrCategory,
    cullScore,
    primaryBadge,
    tierCompleted,
    analyzedAt,
    embeddingVec == null ? null : Object.hashAll(embeddingVec!),
    semanticClusterId,
    isClusterBest,
    clusterBestMediaId,
    Object.hashAll(sceneLabels),
    memeScore,
    personalDelta,
    aiZone,
  ]);
}
