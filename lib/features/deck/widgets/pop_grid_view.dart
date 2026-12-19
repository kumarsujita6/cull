import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/byte_formatter.dart';
import '../../../data/models/image_tier.dart';
import '../../../data/models/media_item.dart';
import '../deck_controller.dart';
import 'media_thumbnail.dart';

class PopGridView extends StatelessWidget {
  const PopGridView({
    required this.board,
    required this.selectedIds,
    required this.thumbnailCache,
    required this.onTogglePop,
    required this.onCommit,
    required this.onZoom,
    required this.canUndo,
    required this.onUndo,
    super.key,
  });

  final List<MediaItem> board;
  final Set<String> selectedIds;
  final ThumbnailCache thumbnailCache;
  final ValueChanged<String> onTogglePop;
  final VoidCallback onCommit;
  final ValueChanged<MediaItem> onZoom;
  final bool canUndo;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final poppedCount = board.where((item) => selectedIds.contains(item.id)).length;
    final ctaLabel = poppedCount == 0
        ? 'Vault All ${board.length} & Next'
        : 'Incinerate $poppedCount & Vault Rest';
    final ctaColor = poppedCount == 0 ? AppColors.keep : AppColors.trash;

    return Column(
      children: <Widget>[
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Tap junk to pop it. Remaining photos get vaulted.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 0.78,
            ),
            itemCount: board.length,
            itemBuilder: (context, index) {
              final item = board[index];
              final isPopped = selectedIds.contains(item.id);
              return _PopTile(
                key: ValueKey<String>('pop-tile-${item.id}'),
                item: item,
                isPopped: isPopped,
                thumbnailCache: thumbnailCache,
                onTap: () {
                  unawaited(HapticFeedback.lightImpact());
                  onTogglePop(item.id);
                },
                onZoom: () => onZoom(item),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Row(
            children: <Widget>[
              Material(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  onTap: canUndo ? onUndo : null,
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: canUndo
                            ? AppColors.border
                            : AppColors.borderSubtle,
                      ),
                    ),
                    child: Icon(
                      Icons.undo_rounded,
                      color: canUndo
                          ? AppColors.textPrimary
                          : AppColors.textMuted,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    key: const ValueKey<String>('pop-grid-commit'),
                    onPressed: () {
                      unawaited(HapticFeedback.mediumImpact());
                      onCommit();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ctaColor,
                      foregroundColor: poppedCount == 0
                          ? AppColors.background
                          : AppColors.textPrimary,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(26),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: Text(ctaLabel),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PopTile extends StatelessWidget {
  const _PopTile({
    required this.item,
    required this.isPopped,
    required this.thumbnailCache,
    required this.onTap,
    required this.onZoom,
    super.key,
  });

  final MediaItem item;
  final bool isPopped;
  final ThumbnailCache thumbnailCache;
  final VoidCallback onTap;
  final VoidCallback onZoom;

  @override
  Widget build(BuildContext context) {
    final analysis = item.analysis;
    final tierColor = analysis != null
        ? Color(analysis.scoreTier.argb)
        : AppColors.textSecondary;

    return AnimatedScale(
      scale: isPopped ? 0.94 : 1.0,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isPopped ? AppColors.trash : AppColors.border,
              width: isPopped ? 2.4 : 1,
            ),
            boxShadow: isPopped
                ? <BoxShadow>[
                    BoxShadow(
                      color: AppColors.trash.withValues(alpha: 0.35),
                      blurRadius: 16,
                    ),
                  ]
                : null,
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              MediaThumbnail(
                mediaId: item.id,
                thumbnailCache: thumbnailCache,
                tier: ImageTier.grid,
                originalWidth: item.width,
                originalHeight: item.height,
                progressive: true,
              ),
              if (isPopped)
                ColoredBox(
                  color: AppColors.trash.withValues(alpha: 0.28),
                ),
              if (analysis != null)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: tierColor.withValues(alpha: 0.55),
                      ),
                    ),
                    child: Text(
                      '${analysis.cullScore}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: tierColor,
                      ),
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
                      color: Colors.black.withValues(alpha: 0.65),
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
              if (isPopped)
                const Center(
                  child: Icon(
                    Icons.local_fire_department_rounded,
                    size: 40,
                    color: AppColors.trash,
                  ),
                ),
              Positioned(
                left: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    ByteFormatter.format(item.sizeBytes),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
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
