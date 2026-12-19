import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/media_item.dart';
import '../../data/models/session_summary.dart';
import '../../intelligence/math/autopilot_bucketer.dart';
import '../../intelligence/models/autopilot_plan.dart';
import '../../intelligence/models/tier2_signals.dart';
import '../deck/deck_controller.dart';

final autopilotControllerProvider =
    NotifierProvider<AutopilotController, AutopilotState>(
      AutopilotController.new,
    );

@immutable
class AutopilotState {
  const AutopilotState({
    this.plan = AutopilotPlan.empty,
    this.mediaById = const <String, MediaItem>{},
    this.selectedIds = const <String>{},
    this.userDeselectedSafeIds = const <String>{},
    this.userSelectedSmartIds = const <String>{},
    this.isCommitting = false,
    this.lastRescueMessage,
    this.rescueNonce = 0,
  });

  final AutopilotPlan plan;
  final Map<String, MediaItem> mediaById;
  final Set<String> selectedIds;

  /// Safe Auto-Clean items manually rescued by the user (never auto-rechecked).
  final Set<String> userDeselectedSafeIds;

  /// Smart Suggestion items manually opted in by the user.
  final Set<String> userSelectedSmartIds;

  final bool isCommitting;
  final String? lastRescueMessage;
  final int rescueNonce;

  int get selectedCount => selectedIds.length;

  int get selectedBytes {
    var total = 0;
    for (final id in selectedIds) {
      total += mediaById[id]?.sizeBytes ?? 0;
    }
    return total;
  }

  List<MediaItem> get selectedItems {
    final items = <MediaItem>[];
    for (final id in selectedIds) {
      final item = mediaById[id];
      if (item != null) {
        items.add(item);
      }
    }
    return items;
  }

  bool isBucketAllSelected(AutopilotBucket bucket) {
    if (bucket.items.isEmpty) {
      return false;
    }
    for (final item in bucket.items) {
      if (!selectedIds.contains(item.id)) {
        return false;
      }
    }
    return true;
  }

  int selectedCountInBucket(AutopilotBucket bucket) {
    var count = 0;
    for (final item in bucket.items) {
      if (selectedIds.contains(item.id)) {
        count += 1;
      }
    }
    return count;
  }

  int selectedBytesInBucket(AutopilotBucket bucket) {
    var total = 0;
    for (final item in bucket.items) {
      if (selectedIds.contains(item.id)) {
        total += item.sizeBytes;
      }
    }
    return total;
  }

  AutopilotState copyWith({
    AutopilotPlan? plan,
    Map<String, MediaItem>? mediaById,
    Set<String>? selectedIds,
    Set<String>? userDeselectedSafeIds,
    Set<String>? userSelectedSmartIds,
    bool? isCommitting,
    String? lastRescueMessage,
    bool clearRescueMessage = false,
    int? rescueNonce,
  }) {
    return AutopilotState(
      plan: plan ?? this.plan,
      mediaById: mediaById ?? this.mediaById,
      selectedIds: selectedIds ?? this.selectedIds,
      userDeselectedSafeIds:
          userDeselectedSafeIds ?? this.userDeselectedSafeIds,
      userSelectedSmartIds: userSelectedSmartIds ?? this.userSelectedSmartIds,
      isCommitting: isCommitting ?? this.isCommitting,
      lastRescueMessage: clearRescueMessage
          ? null
          : (lastRescueMessage ?? this.lastRescueMessage),
      rescueNonce: rescueNonce ?? this.rescueNonce,
    );
  }
}

/// Riverpod controller orchestrating Auto-Pilot's safe pre-sorting dashboard.
///
/// Auto-Pilot NEVER silently deletes photos. Confirming always routes through
/// `DeckController.stageBatchAndCommitTrash` (single native Android
/// `MediaStore.createTrashRequest` batch Recycle Bin call), keeping staged
/// items safe in the Trash Tray if cancelled.
class AutopilotController extends Notifier<AutopilotState> {
  Set<String> _userDeselectedSafeIds = <String>{};
  Set<String> _userSelectedSmartIds = <String>{};
  int _rescueNonce = 0;
  String? _lastRescueMessage;

  @override
  AutopilotState build() {
    final deckState = ref.watch(deckControllerProvider);
    final excludedIds = <String>{
      ...deckState.reviewedIds,
      ...deckState.trashTray.map((item) => item.id),
    };

    final mediaById = <String, MediaItem>{};
    final records = <AutopilotItemRecord>[];

    for (final item in deckState.deck) {
      if (excludedIds.contains(item.id)) {
        continue;
      }
      final analysis = item.analysis;
      if (analysis == null) {
        continue;
      }
      mediaById[item.id] = item;
      records.add(
        AutopilotItemRecord(
          id: item.id,
          sizeBytes: item.sizeBytes,
          createdAt: item.createdAt,
          albumName: item.albumName,
          analysis: analysis,
          isVideo: item.isVideo,
        ),
      );
    }

    final plan = AutopilotBucketer.build(
      records: records,
      excludedIds: excludedIds,
      now: DateTime.now(),
    );

    final validActionableIds = <String>{
      for (final item in plan.safeCleanItems) item.id,
      for (final item in plan.smartSuggestionItems) item.id,
    };

    // Prune stale IDs that were trashed, vaulted, or moved out of scope.
    _userDeselectedSafeIds = _userDeselectedSafeIds
        .where(validActionableIds.contains)
        .toSet();
    _userSelectedSmartIds = _userSelectedSmartIds
        .where(validActionableIds.contains)
        .toSet();

    final selectedIds = <String>{
      for (final id in plan.defaultSelectedIds)
        if (!_userDeselectedSafeIds.contains(id)) id,
      for (final id in _userSelectedSmartIds)
        if (validActionableIds.contains(id)) id,
    };

    return AutopilotState(
      plan: plan,
      mediaById: mediaById,
      selectedIds: selectedIds,
      userDeselectedSafeIds: Set<String>.unmodifiable(_userDeselectedSafeIds),
      userSelectedSmartIds: Set<String>.unmodifiable(_userSelectedSmartIds),
      isCommitting: deckState.isCommittingTrash,
      lastRescueMessage: _lastRescueMessage,
      rescueNonce: _rescueNonce,
    );
  }

  /// Toggles selection of a single thumbnail in Zone 1 or Zone 2.
  ///
  /// Unchecking a Safe Auto-Clean (or previously selected AI-suggested) item
  /// records a rescue signal in the on-device [AdaptiveLearner].
  void toggleItem(AutopilotItemRecord record) {
    final id = record.id;
    final zone = _zoneOf(record);
    if (zone == AiZone.protected) {
      return;
    }

    final nextSelected = Set<String>.of(state.selectedIds);
    final wasSelected = nextSelected.contains(id);

    if (wasSelected) {
      nextSelected.remove(id);
      if (zone == AiZone.safeClean) {
        _userDeselectedSafeIds = <String>{..._userDeselectedSafeIds, id};
      } else {
        _userSelectedSmartIds = Set<String>.of(_userSelectedSmartIds)
          ..remove(id);
      }

      final mediaItem = state.mediaById[id];
      if (mediaItem != null) {
        unawaited(
          ref
              .read(deckControllerProvider.notifier)
              .recordAutopilotRescue(mediaItem),
        );
      }
      _rescueNonce += 1;
      _lastRescueMessage = 'Rescued · AI learned';
      state = state.copyWith(
        selectedIds: nextSelected,
        userDeselectedSafeIds: Set<String>.unmodifiable(_userDeselectedSafeIds),
        userSelectedSmartIds: Set<String>.unmodifiable(_userSelectedSmartIds),
        lastRescueMessage: _lastRescueMessage,
        rescueNonce: _rescueNonce,
      );
      return;
    }

    nextSelected.add(id);
    if (zone == AiZone.safeClean) {
      _userDeselectedSafeIds = Set<String>.of(_userDeselectedSafeIds)
        ..remove(id);
    } else {
      _userSelectedSmartIds = <String>{..._userSelectedSmartIds, id};
    }

    state = state.copyWith(
      selectedIds: nextSelected,
      userDeselectedSafeIds: Set<String>.unmodifiable(_userDeselectedSafeIds),
      userSelectedSmartIds: Set<String>.unmodifiable(_userSelectedSmartIds),
    );
  }

  /// Toggles an entire reason bucket between Select All and Clear.
  void toggleBucket(AutopilotBucket bucket) {
    final allSelected = state.isBucketAllSelected(bucket);
    final nextSelected = Set<String>.of(state.selectedIds);
    final nextDeselectedSafe = Set<String>.of(_userDeselectedSafeIds);
    final nextSelectedSmart = Set<String>.of(_userSelectedSmartIds);

    if (allSelected) {
      for (final record in bucket.items) {
        nextSelected.remove(record.id);
        if (bucket.zone == AiZone.safeClean) {
          nextDeselectedSafe.add(record.id);
          final mediaItem = state.mediaById[record.id];
          if (mediaItem != null) {
            unawaited(
              ref
                  .read(deckControllerProvider.notifier)
                  .recordAutopilotRescue(mediaItem),
            );
          }
        } else {
          nextSelectedSmart.remove(record.id);
        }
      }
      if (bucket.zone == AiZone.safeClean && bucket.items.isNotEmpty) {
        _rescueNonce += 1;
        _lastRescueMessage = 'Rescued · AI learned';
      }
    } else {
      for (final record in bucket.items) {
        nextSelected.add(record.id);
        if (bucket.zone == AiZone.safeClean) {
          nextDeselectedSafe.remove(record.id);
        } else {
          nextSelectedSmart.add(record.id);
        }
      }
    }

    _userDeselectedSafeIds = nextDeselectedSafe;
    _userSelectedSmartIds = nextSelectedSmart;
    state = state.copyWith(
      selectedIds: nextSelected,
      userDeselectedSafeIds: Set<String>.unmodifiable(_userDeselectedSafeIds),
      userSelectedSmartIds: Set<String>.unmodifiable(_userSelectedSmartIds),
      lastRescueMessage: _lastRescueMessage,
      rescueNonce: _rescueNonce,
    );
  }

  /// Stages all checked items safely in the Trash Tray without deleting.
  int stageSelectedInTray() {
    final items = state.selectedItems;
    if (items.isEmpty) {
      return 0;
    }
    ref.read(deckControllerProvider.notifier).stageBatchItems(items);
    return items.length;
  }

  /// Stages all checked items and invokes Cull's single native batch Recycle Bin call.
  /// If the user cancels the OS dialog, items stay safely in the Trash Tray.
  Future<TrashCommitResult> confirmAndRecycle() async {
    final items = state.selectedItems;
    if (items.isEmpty || state.isCommitting) {
      return const TrashCommitResult(
        trashedIds: <String>[],
        remainingCount: 0,
      );
    }

    state = state.copyWith(isCommitting: true);
    final result = await ref
        .read(deckControllerProvider.notifier)
        .stageBatchAndCommitTrash(items);
    if (!ref.mounted) {
      return result;
    }
    state = state.copyWith(isCommitting: false);
    return result;
  }

  AiZone _zoneOf(AutopilotItemRecord record) {
    for (final bucket in state.plan.safeAutoCleanBuckets) {
      if (bucket.items.any((entry) => entry.id == record.id)) {
        return AiZone.safeClean;
      }
    }
    for (final bucket in state.plan.smartSuggestionBuckets) {
      if (bucket.items.any((entry) => entry.id == record.id)) {
        return AiZone.smartSuggest;
      }
    }
    return AiZone.protected;
  }
}
