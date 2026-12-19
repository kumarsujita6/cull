import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/byte_formatter.dart';
import '../../../data/models/image_tier.dart';
import '../../../data/models/media_item.dart';
import '../deck_controller.dart';
import 'media_thumbnail.dart';

class BurstShowdownView extends StatelessWidget {
  const BurstShowdownView({
    required this.cluster,
    required this.remainingClusterCount,
    required this.winnerIds,
    required this.thumbnailCache,
    required this.onToggleWinner,
    required this.onCommit,
    required this.onZoom,
    required this.onSwitchToLightTable,
    required this.onSwitchToPopGrid,
    super.key,
  });

  final MediaCluster? cluster;
  final int remainingClusterCount;
  final Set<String> winnerIds;
  final ThumbnailCache thumbnailCache;
  final ValueChanged<String> onToggleWinner;
  final VoidCallback onCommit;
  final ValueChanged<MediaItem> onZoom;
  final VoidCallback onSwitchToLightTable;
  final VoidCallback onSwitchToPopGrid;

  @override
  Widget build(BuildContext context) {
    final active = cluster;
    if (active == null) {
      return _EmptyShowdownView(
        onLightTable: onSwitchToLightTable,
        onPopGrid: onSwitchToPopGrid,
      );
    }

    final runnerUps = active.items
        .where((item) => !winnerIds.contains(item.id))
        .toList();
    final stagedBytes = runnerUps.fold<int>(
      0,
      (sum, item) => sum + item.sizeBytes,
    );
    final noun = runnerUps.length == 1 ? 'Runner-Up' : 'Runner-Ups';

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Row(
            children: <Widget>[
              Text(
                '${active.title} • ${active.items.length} photos',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                '$remainingClusterCount cluster${remainingClusterCount == 1 ? '' : 's'} left',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 0.78,
            ),
            itemCount: active.items.length,
            itemBuilder: (context, index) {
              final item = active.items[index];
              final isWinner = winnerIds.contains(item.id);
              final isAiBest = active.recommendedWinnerIds.contains(item.id);
              return _ShowdownTile(
                key: ValueKey<String>('showdown-tile-${item.id}'),
                item: item,
                isWinner: isWinner,
                isAiBest: isAiBest,
                thumbnailCache: thumbnailCache,
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  onToggleWinner(item.id);
                },
                onZoom: () => onZoom(item),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              key: const ValueKey<String>('showdown-commit'),
              onPressed: () {
                unawaited(HapticFeedback.mediumImpact());
                onCommit();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: runnerUps.isEmpty
                    ? AppColors.keep
                    : AppColors.trash,
                foregroundColor: runnerUps.isEmpty
                    ? AppColors.background
                    : AppColors.textPrimary,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26),
                ),
                textStyle: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text(
                runnerUps.isEmpty
                    ? 'Keep All Selected'
                    : 'Keep Selected & Stage ${runnerUps.length} $noun '
                          '(${ByteFormatter.format(stagedBytes)})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ShowdownTile extends StatelessWidget {
  const _ShowdownTile({
    required this.item,
    required this.isWinner,
    required this.isAiBest,
    required this.thumbnailCache,
    required this.onTap,
    required this.onZoom,
    super.key,
  });

  final MediaItem item;
  final bool isWinner;
  final bool isAiBest;
  final ThumbnailCache thumbnailCache;
  final VoidCallback onTap;
  final VoidCallback onZoom;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isWinner ? AppColors.keep : AppColors.border,
            width: isWinner ? 2.4 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Opacity(
              opacity: isWinner ? 1.0 : 0.62,
              child: MediaThumbnail(
                mediaId: item.id,
                thumbnailCache: thumbnailCache,
                tier: ImageTier.grid,
                originalWidth: item.width,
                originalHeight: item.height,
                progressive: true,
              ),
            ),
            if (isAiBest)
              Positioned(
                top: 8,
                left: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.keep.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.workspace_premium_rounded,
                        size: 13,
                        color: AppColors.background,
                      ),
                      SizedBox(width: 3),
                      Text(
                        'Best',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.background,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              top: 8,
              right: 8,
              child: GestureDetector(
                onTap: onZoom,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.68),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.zoom_in_rounded,
                    size: 16,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 8,
              right: 8,
              bottom: 8,
              child: Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      ByteFormatter.format(item.sizeBytes),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isWinner ? AppColors.keep : AppColors.trash,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      isWinner ? 'KEEP' : 'STAGE',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: isWinner
                            ? AppColors.background
                            : AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyShowdownView extends StatelessWidget {
  const _EmptyShowdownView({
    required this.onLightTable,
    required this.onPopGrid,
  });

  final VoidCallback onLightTable;
  final VoidCallback onPopGrid;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: AppColors.border),
        ),
        padding: const EdgeInsets.all(28),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.collections_outlined,
                size: 46,
                color: AppColors.textMuted,
              ),
              const SizedBox(height: 16),
              const Text(
                'No bursts or duplicates left',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Your deck has no grouped similar shots right now.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onLightTable,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.border),
                      ),
                      child: const Text('Light Table'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: onPopGrid,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.textPrimary,
                        foregroundColor: AppColors.background,
                        elevation: 0,
                      ),
                      child: const Text('Pop Grid'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
