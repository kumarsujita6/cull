import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/byte_formatter.dart';
import '../../data/models/image_tier.dart';
import '../../data/models/media_item.dart';
import '../../data/models/review_status.dart';
import '../../intelligence/workers/gallery_indexer.dart';
import '../autopilot/autopilot_screen.dart';
import '../settings/settings_sheet.dart';
import '../tray/trash_tray_screen.dart';
import 'deck_controller.dart';
import 'widgets/album_picker_sheet.dart';
import 'widgets/burst_showdown_view.dart';
import 'widgets/light_table_view.dart';
import 'widgets/photo_zoom_modal.dart';
import 'widgets/pop_grid_view.dart';

class DeckScreen extends ConsumerStatefulWidget {
  const DeckScreen({super.key});

  @override
  ConsumerState<DeckScreen> createState() => _DeckScreenState();
}

class _DeckScreenState extends ConsumerState<DeckScreen> {
  String _lastPreloadSignature = '';

  void _preloadNextThumbnails(DeckState state) {
    final deck = state.deck;
    if (deck.isEmpty) {
      return;
    }
    final signature =
        '${state.activeMode.name}|${deck.take(16).map((item) => item.id).join('|')}';
    if (signature == _lastPreloadSignature) {
      return;
    }
    _lastPreloadSignature = signature;
    final cache = ref.read(thumbnailCacheProvider);
    // Preload HD preview for current photo + next 3 upcoming photos.
    cache.preloadTier(deck.take(4), ImageTier.preview);
    // Preload compact micro thumbnails for surrounding filmstrip window.
    cache.preloadTier(deck.take(16), ImageTier.micro);
    if (state.activeMode == CleanupMode.popGrid) {
      cache.preloadTier(state.popGridBoard, ImageTier.grid);
    } else if (state.activeMode == CleanupMode.burstShowdown &&
        state.activeCluster != null) {
      cache.preloadTier(state.activeCluster!.items, ImageTier.grid);
    }
  }

  Future<void> _openAlbumPicker() async {
    final state = ref.read(deckControllerProvider);
    final selected = await AlbumPickerSheet.show(
      context,
      albums: state.albums,
      selectedAlbum: state.selectedAlbum,
    );
    if (selected != null && mounted) {
      await ref.read(deckControllerProvider.notifier).selectAlbum(selected);
    }
  }

  Future<void> _openTrashTray() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const TrashTrayScreen(),
      ),
    );
  }

  Future<void> _handleQuickSweep() async {
    final state = ref.read(deckControllerProvider);
    final junkItems = state.highConfidenceJunkItems;
    if (junkItems.isEmpty) {
      return;
    }

    final confirmed = await _QuickSweepSheet.show(
      context,
      items: junkItems,
      totalBytes: state.quickSweepBytes,
      thumbnailCache: ref.read(thumbnailCacheProvider),
    );
    if (confirmed != true || !mounted) {
      return;
    }

    unawaited(HapticFeedback.mediumImpact());
    ref.read(deckControllerProvider.notifier).quickSweepStageJunk();
    await _openTrashTray();
  }

  Future<void> _handleUndo() async {
    final controller = ref.read(deckControllerProvider.notifier);
    if (!ref.read(deckControllerProvider).canUndo) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    await controller.undo();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(deckControllerProvider);
    final cache = ref.watch(thumbnailCacheProvider);
    final controller = ref.read(deckControllerProvider.notifier);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _preloadNextThumbnails(state);
      }
    });

    final albumTitle = state.selectedAlbum?.displayName ?? 'All Photos';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.overlayStyle,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Column(
            children: <Widget>[
              _TopHud(
                albumTitle: albumTitle,
                stagedBytes: state.stagedBytes,
                stagedCount: state.stagedCount,
                currentCombo: state.currentCombo,
                onTapAlbum: _openAlbumPicker,
                onTapTray: _openTrashTray,
                onTapSettings: () => SettingsSheet.show(context),
              ),
              _ModeSwitcherBar(
                activeMode: state.activeMode,
                onSelect: (mode) {
                  unawaited(HapticFeedback.selectionClick());
                  controller.setMode(mode);
                },
              ),
              _IndexingBar(progress: state.indexingProgress),
              if (state.activeMode != CleanupMode.autoPilot)
                _SmartPurgeToolbar(
                  sortMode: state.sortMode,
                  quickSweepCount: state.quickSweepCount,
                  quickSweepBytes: state.quickSweepBytes,
                  showQuickSweep: state.canQuickSweep,
                  feedback: state.lastFeedback,
                  onToggleSort: controller.toggleSortMode,
                  onQuickSweep: _handleQuickSweep,
                ),
              if (state.permissionStatus == GalleryPermissionStatus.limited)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: _LimitedAccessPill(
                    onTap: controller.manageLimitedPhotos,
                  ),
                ),
              Expanded(
                child: _buildActiveMode(context, state, cache, controller),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveMode(
    BuildContext context,
    DeckState state,
    ThumbnailCache cache,
    DeckController controller,
  ) {
    if (state.isLoadingAlbum && state.deck.isEmpty) {
      return const Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: AppColors.textSecondary,
          ),
        ),
      );
    }

    if (state.deck.isEmpty &&
        !(state.activeMode == CleanupMode.bossFight && state.isBossDefeated)) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: _EmptyDeckView(
          albumName: state.selectedAlbum?.displayName ?? 'this album',
          stagedCount: state.stagedCount,
          stagedBytes: state.stagedBytes,
          errorMessage: state.errorMessage,
          onSwitchAlbum: _openAlbumPicker,
          onOpenTray: _openTrashTray,
        ),
      );
    }

    switch (state.activeMode) {
      case CleanupMode.autoPilot:
        return const AutopilotScreen();
      case CleanupMode.lightTable:
        return LightTableView(
          items: state.deck,
          thumbnailCache: cache,
          stagedCount: state.stagedCount,
          canUndo: state.canUndo,
          onIncinerate: (item) => controller.stageItem(item),
          onVault: (item) => unawaited(controller.keepItem(item)),
          onUndo: _handleUndo,
          onOpenTray: _openTrashTray,
          onTapCard: (item) => PhotoZoomModal.show(context, item),
          onScrubTo: controller.scrubToCard,
        );
      case CleanupMode.popGrid:
        return PopGridView(
          board: state.popGridBoard,
          selectedIds: state.popSelectedIds,
          thumbnailCache: cache,
          onTogglePop: controller.togglePopSelection,
          onCommit: () => unawaited(controller.commitPopGridBoard()),
          onZoom: (item) => PhotoZoomModal.show(context, item),
          canUndo: state.canUndo,
          onUndo: _handleUndo,
        );
      case CleanupMode.burstShowdown:
        return BurstShowdownView(
          cluster: state.activeCluster,
          remainingClusterCount: state.availableClusters.length,
          winnerIds: state.showdownWinnerIds,
          thumbnailCache: cache,
          onToggleWinner: controller.toggleShowdownWinner,
          onCommit: () => unawaited(controller.commitShowdownCluster()),
          onZoom: (item) => PhotoZoomModal.show(context, item),
          onSwitchToLightTable: () =>
              controller.setMode(CleanupMode.lightTable),
          onSwitchToPopGrid: () => controller.setMode(CleanupMode.popGrid),
        );
      case CleanupMode.bossFight:
        return LightTableView(
          items: state.bossFightQueue,
          thumbnailCache: cache,
          stagedCount: state.stagedCount,
          canUndo: state.canUndo,
          isBossMode: true,
          bossTargetBytes: state.bossTargetBytes,
          bossCurrentHpBytes: state.bossCurrentHpBytes,
          bossHpFraction: state.bossHpFraction,
          isBossDefeated: state.isBossDefeated,
          onExitBossMode: () => controller.setMode(CleanupMode.lightTable),
          onIncinerate: (item) =>
              controller.stageItem(item, fromBossFight: true),
          onVault: (item) => unawaited(controller.keepItem(item)),
          onUndo: _handleUndo,
          onOpenTray: _openTrashTray,
          onTapCard: (item) => PhotoZoomModal.show(context, item),
          onScrubTo: controller.scrubToCard,
        );
    }
  }
}

class _TopHud extends StatelessWidget {
  const _TopHud({
    required this.albumTitle,
    required this.stagedBytes,
    required this.stagedCount,
    required this.currentCombo,
    required this.onTapAlbum,
    required this.onTapTray,
    required this.onTapSettings,
  });

  final String albumTitle;
  final int stagedBytes;
  final int stagedCount;
  final int currentCombo;
  final VoidCallback onTapAlbum;
  final VoidCallback onTapTray;
  final VoidCallback onTapSettings;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 10, 6),
      child: Row(
        children: <Widget>[
          Flexible(
            flex: 3,
            child: _HudPillButton(
              key: const ValueKey<String>('album-selector-pill'),
              onTap: onTapAlbum,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Flexible(
                    child: Text(
                      albumTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 17,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            flex: 3,
            child: _StagedOdometerPill(stagedBytes: stagedBytes),
          ),
          if (currentCombo >= 3) ...<Widget>[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.skip.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: AppColors.skip.withValues(alpha: 0.55),
                ),
              ),
              child: Text(
                '${currentCombo}x',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.skip,
                ),
              ),
            ),
          ],
          const Spacer(),
          _TrashTrayPill(count: stagedCount, onTap: onTapTray),
          const SizedBox(width: 2),
          IconButton(
            tooltip: 'Settings',
            visualDensity: VisualDensity.compact,
            onPressed: onTapSettings,
            icon: const Icon(
              Icons.tune_rounded,
              size: 19,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeSwitcherBar extends StatelessWidget {
  const _ModeSwitcherBar({
    required this.activeMode,
    required this.onSelect,
  });

  final CleanupMode activeMode;
  final ValueChanged<CleanupMode> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 6),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: CleanupMode.values.map((mode) {
          final isSelected = mode == activeMode;
          return Expanded(
            child: GestureDetector(
              key: ValueKey<String>('mode-${mode.name}'),
              onTap: () => onSelect(mode),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.surfaceElevated
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected ? AppColors.border : Colors.transparent,
                  ),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    mode.label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _HudPillButton extends StatelessWidget {
  const _HudPillButton({
    required this.onTap,
    required this.child,
    super.key,
  });

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.border),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _StagedOdometerPill extends StatelessWidget {
  const _StagedOdometerPill({required this.stagedBytes});

  final int stagedBytes;

  @override
  Widget build(BuildContext context) {
    final hasStaged = stagedBytes > 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: hasStaged
              ? AppColors.trash.withValues(alpha: 0.45)
              : AppColors.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: hasStaged ? AppColors.trash : AppColors.textMuted,
            ),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: stagedBytes.toDouble()),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              builder: (context, animatedBytes, _) {
                return Text(
                  '${ByteFormatter.format(animatedBytes.round())} staged',
                  key: const ValueKey<String>('staged-odometer-text'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                    color: hasStaged
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _TrashTrayPill extends StatelessWidget {
  const _TrashTrayPill({
    required this.count,
    required this.onTap,
  });

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasItems = count > 0;
    return Material(
      color: hasItems
          ? AppColors.trash.withValues(alpha: 0.16)
          : AppColors.surface,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        key: const ValueKey<String>('trash-tray-pill'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: hasItems
                  ? AppColors.trash.withValues(alpha: 0.55)
                  : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.delete_outline_rounded,
                size: 16,
                color: hasItems ? AppColors.trash : AppColors.textSecondary,
              ),
              const SizedBox(width: 4),
              Container(
                constraints: const BoxConstraints(minWidth: 18),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: hasItems ? AppColors.trash : AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  key: const ValueKey<String>('trash-tray-badge'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: hasItems
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IndexingBar extends StatelessWidget {
  const _IndexingBar({required this.progress});

  final IndexingProgress progress;

  @override
  Widget build(BuildContext context) {
    final active = progress.isRunning && progress.total > 0;
    return AnimatedOpacity(
      opacity: active ? 1 : 0,
      duration: const Duration(milliseconds: 280),
      child: active
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  height: 2,
                  child: LinearProgressIndicator(
                    value: progress.fraction,
                    backgroundColor: AppColors.surfaceElevated,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      AppColors.keep,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 3, right: 14),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'Analyzing ${progress.completed} / ${progress.total}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                ),
              ],
            )
          : const SizedBox(height: 2),
    );
  }
}

class _SmartPurgeToolbar extends StatelessWidget {
  const _SmartPurgeToolbar({
    required this.sortMode,
    required this.quickSweepCount,
    required this.quickSweepBytes,
    required this.showQuickSweep,
    required this.feedback,
    required this.onToggleSort,
    required this.onQuickSweep,
  });

  final DeckSortMode sortMode;
  final int quickSweepCount;
  final int quickSweepBytes;
  final bool showQuickSweep;
  final FeedbackChipEvent? feedback;
  final VoidCallback onToggleSort;
  final VoidCallback onQuickSweep;

  @override
  Widget build(BuildContext context) {
    final isSmart = sortMode == DeckSortMode.smartPurge;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
      child: Row(
        children: <Widget>[
          Material(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              key: const ValueKey<String>('sort-toggle-pill'),
              onTap: onToggleSort,
              borderRadius: BorderRadius.circular(18),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isSmart
                        ? AppColors.keep.withValues(alpha: 0.4)
                        : AppColors.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      isSmart
                          ? Icons.auto_awesome_rounded
                          : Icons.schedule_rounded,
                      size: 13,
                      color: isSmart ? AppColors.keep : AppColors.textSecondary,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isSmart ? 'Smart Purge' : 'Newest First',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (feedback != null) ...<Widget>[
            const SizedBox(width: 8),
            Container(
              key: ValueKey<int>(feedback!.nonce),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: (feedback!.isPositive ? AppColors.keep : AppColors.trash)
                    .withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                feedback!.text,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: feedback!.isPositive
                      ? AppColors.keep
                      : AppColors.trash,
                ),
              ),
            ),
          ],
          const Spacer(),
          if (showQuickSweep)
            Flexible(
              child: Material(
                color: AppColors.trash.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  key: const ValueKey<String>('quick-sweep-pill'),
                  onTap: onQuickSweep,
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: AppColors.trash.withValues(alpha: 0.55),
                      ),
                    ),
                    child: Text(
                      'Quick Sweep $quickSweepCount Junk '
                      '(${ByteFormatter.format(quickSweepBytes)})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.trash,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _QuickSweepSheet extends StatelessWidget {
  const _QuickSweepSheet({
    required this.items,
    required this.totalBytes,
    required this.thumbnailCache,
  });

  final List<MediaItem> items;
  final int totalBytes;
  final ThumbnailCache thumbnailCache;

  static Future<bool?> show(
    BuildContext context, {
    required List<MediaItem> items,
    required int totalBytes,
    required ThumbnailCache thumbnailCache,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (_) => _QuickSweepSheet(
        items: items,
        totalBytes: totalBytes,
        thumbnailCache: thumbnailCache,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preview = items.take(6).toList();
    final formatted = ByteFormatter.format(totalBytes);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(color: AppColors.border),
          left: BorderSide(color: AppColors.border),
          right: BorderSide(color: AppColors.border),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Stage ${items.length} High-Confidence Junk?',
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$formatted will be staged safely in your Trash Tray. '
                'Nothing is deleted until you confirm Android\'s Recycle Bin prompt.',
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 64,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: preview.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final item = preview[index];
                    final bytes = thumbnailCache.getCached(
                      item.id,
                      tier: ImageTier.micro,
                    );
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 56,
                        height: 64,
                        child: bytes != null
                            ? Image.memory(bytes, fit: BoxFit.cover)
                            : const ColoredBox(
                                color: AppColors.surfaceElevated,
                                child: Icon(
                                  Icons.photo_outlined,
                                  size: 20,
                                  color: AppColors.textMuted,
                                ),
                              ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.trash,
                    foregroundColor: AppColors.textPrimary,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(25),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: Text('Stage ${items.length} Items in Trash Tray'),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text(
                  'Cancel',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LimitedAccessPill extends StatelessWidget {
  const _LimitedAccessPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: const Row(
            children: <Widget>[
              Icon(
                Icons.photo_library_outlined,
                size: 16,
                color: AppColors.skip,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Limited photo access enabled',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              Text(
                'Manage',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyDeckView extends StatelessWidget {
  const _EmptyDeckView({
    required this.albumName,
    required this.stagedCount,
    required this.stagedBytes,
    required this.onSwitchAlbum,
    required this.onOpenTray,
    this.errorMessage,
  });

  final String albumName;
  final int stagedCount;
  final int stagedBytes;
  final String? errorMessage;
  final VoidCallback onSwitchAlbum;
  final VoidCallback onOpenTray;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(28),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: AppColors.keep.withValues(alpha: 0.14),
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.keep.withValues(alpha: 0.45),
                ),
              ),
              child: const Icon(
                Icons.celebration_rounded,
                size: 36,
                color: AppColors.keep,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              errorMessage != null ? 'Something went wrong' : 'Deck Cleared!',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              errorMessage ?? 'You reviewed every photo in $albumName.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14.5,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 26),
            if (stagedCount > 0) ...<Widget>[
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: onOpenTray,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.trash,
                    foregroundColor: AppColors.textPrimary,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(25),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: Text(
                    'Review Trash Tray ($stagedCount • ${ByteFormatter.format(stagedBytes)})',
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton(
                onPressed: onSwitchAlbum,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                ),
                child: const Text('Switch Album'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
