/// Immutable row model for the SQLite `user_preference_weights` table.
class PreferenceWeight {
  const PreferenceWeight({
    required this.featureKey,
    required this.weight,
    required this.rescues,
    required this.manualTrashes,
    required this.updatedAt,
  });

  final String featureKey;
  final double weight;
  final int rescues;
  final int manualTrashes;
  final int updatedAt;

  PreferenceWeight copyWith({
    double? weight,
    int? rescues,
    int? manualTrashes,
    int? updatedAt,
  }) {
    return PreferenceWeight(
      featureKey: featureKey,
      weight: weight ?? this.weight,
      rescues: rescues ?? this.rescues,
      manualTrashes: manualTrashes ?? this.manualTrashes,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'feature_key': featureKey,
      'weight': weight,
      'rescues': rescues,
      'manual_trashes': manualTrashes,
      'updated_at': updatedAt,
    };
  }

  factory PreferenceWeight.fromMap(Map<String, Object?> map) {
    return PreferenceWeight(
      featureKey: map['feature_key']! as String,
      weight: (map['weight'] as num?)?.toDouble() ?? 0.0,
      rescues: (map['rescues'] as num?)?.toInt() ?? 0,
      manualTrashes: (map['manual_trashes'] as num?)?.toInt() ?? 0,
      updatedAt: (map['updated_at'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is PreferenceWeight &&
        other.featureKey == featureKey &&
        other.weight == weight &&
        other.rescues == rescues &&
        other.manualTrashes == manualTrashes &&
        other.updatedAt == updatedAt;
  }

  @override
  int get hashCode =>
      Object.hash(featureKey, weight, rescues, manualTrashes, updatedAt);
}
