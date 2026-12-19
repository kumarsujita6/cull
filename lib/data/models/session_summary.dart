import 'package:flutter/foundation.dart';

@immutable
class CleanupHistoryEntry {
  const CleanupHistoryEntry({
    required this.deletedCount,
    required this.freedBytes,
    required this.completedAt,
    this.id,
  });

  final int? id;
  final int deletedCount;
  final int freedBytes;
  final DateTime completedAt;
}

@immutable
class LifetimeStats {
  const LifetimeStats({
    required this.totalCleared,
    required this.totalFreedBytes,
  });

  static const LifetimeStats empty = LifetimeStats(
    totalCleared: 0,
    totalFreedBytes: 0,
  );

  final int totalCleared;
  final int totalFreedBytes;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is LifetimeStats &&
        other.totalCleared == totalCleared &&
        other.totalFreedBytes == totalFreedBytes;
  }

  @override
  int get hashCode => Object.hash(totalCleared, totalFreedBytes);
}

@immutable
class SessionSummary {
  const SessionSummary({
    required this.clearedCount,
    required this.freedBytes,
    required this.lifetimeStats,
    this.remainingInTray = 0,
  });

  final int clearedCount;
  final int freedBytes;
  final LifetimeStats lifetimeStats;
  final int remainingInTray;
}

@immutable
class TrashCommitResult {
  const TrashCommitResult({
    required this.trashedIds,
    required this.remainingCount,
    this.cancelled = false,
    this.unsupported = false,
    this.errorMessage,
    this.summary,
  });

  final List<String> trashedIds;
  final int remainingCount;
  final bool cancelled;
  final bool unsupported;
  final String? errorMessage;
  final SessionSummary? summary;

  bool get didTrashAny => trashedIds.isNotEmpty;
  bool get hasPartialRemainder => didTrashAny && remainingCount > 0;
}
