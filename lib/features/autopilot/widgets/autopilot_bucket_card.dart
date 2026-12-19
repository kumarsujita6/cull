import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/byte_formatter.dart';
import '../../../data/models/image_tier.dart';
import '../../../data/models/media_item.dart';
import '../../../intelligence/models/autopilot_plan.dart';
import '../../../intelligence/models/tier2_signals.dart';
import '../../deck/deck_controller.dart';
import '../../deck/widgets/media_thumbnail.dart';

/// Pitch-black AMOLED reason bucket card with a 3-column micro thumbnail grid,
/// optional "Best Shot kept ✓" pill, and 1-tap "Select All / Clear" toggle.
class AutopilotBucketCard extends StatelessWidget {
  const AutopilotBucketCard({
    required this.bucket,
    required this.selectedIds,
    required this.mediaById,
    required this.thumbnailCache,
    required this.onToggleItem,
    required this.onToggleBucket,
    required this.onLongPressZoom,
    super.key,
  });

  final AutopilotBucket bucket;
  final Set<String> selectedIds;
  final Map<String, MediaItem> mediaById;
  final ThumbnailCache thumbnailCache;
  final ValueChanged<AutopilotItemRecord> onToggleItem;
  final VoidCallback onToggleBucket;
  final ValueChanged<MediaItem> onLongPressZoom;

  @override
  Widget build(BuildContext context) {
    final isSafeZone = bucket.zone == AiZone.safeClean;
    final accent = isSafeZone ? AppColors.trash : AppColors.skip;
    final allSelected =
        bucket.items.isNotEmpty &&
        bucket.items.every((item) => selectedIds.contains(item.id));
    final selectedCount = bucket.items
        .where((item) => selectedIds.contains(item.id))
        .length;

    return Container(
      key: ValueKey<String>('autopilot-bucket-${bucket.id}'),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            bucket.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        if (bucket.badgeText != null) ...<Widget>[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.keep.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: AppColors.keep.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Text(
                              bucket.badgeText!,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: AppColors.keep,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$selectedCount/${bucket.count} selected · '
                      '${ByteFormatter.format(bucket.totalBytes)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: allSelected
                    ? accent.withValues(alpha: 0.16)
                    : AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  key: ValueKey<String>('autopilot-bucket-toggle-${bucket.id}'),
                  onTap: () {
                    unawaited(HapticFeedback.selectionClick());
                    onToggleBucket();
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: allSelected
                            ? accent.withValues(alpha: 0.55)
                            : AppColors.border,
                      ),
                    ),
                    child: Text(
                      allSelected
                          ? 'Clear'
                          : 'Select All (${bucket.count} · '
                                '${ByteFormatter.format(bucket.totalBytes)})',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: allSelected ? accent : AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
              childAspectRatio: 0.88,
            ),
            itemCount: bucket.items.length,
            itemBuilder: (context, index) {
              final record = bucket.items[index];
              final isSelected = selectedIds.contains(record.id);
              final mediaItem = mediaById[record.id];
              return _AutopilotThumbTile(
                key: ValueKey<String>('autopilot-item-${record.id}'),
                record: record,
                isSelected: isSelected,
                accentColor: accent,
                thumbnailCache: thumbnailCache,
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  onToggleItem(record);
                },
                onLongPress: mediaItem != null
                    ? () {
                        unawaited(HapticFeedback.lightImpact());
                        onLongPressZoom(mediaItem);
                      }
                    : null,
              );
            },
          ),
        ],
      ),
    );
  }
}

class _AutopilotThumbTile extends StatelessWidget {
  const _AutopilotThumbTile({
    required this.record,
    required this.isSelected,
    required this.accentColor,
    required this.thumbnailCache,
    required this.onTap,
    this.onLongPress,
    super.key,
  });

  final AutopilotItemRecord record;
  final bool isSelected;
  final Color accentColor;
  final ThumbnailCache thumbnailCache;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? accentColor : AppColors.border,
            width: isSelected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Opacity(
              opacity: isSelected ? 1.0 : 0.55,
              child: MediaThumbnail(
                mediaId: record.id,
                thumbnailCache: thumbnailCache,
                tier: ImageTier.micro,
                progressive: false,
                fit: BoxFit.cover,
              ),
            ),
            if (isSelected)
              ColoredBox(
                color: accentColor.withValues(alpha: 0.14),
              ),
            Positioned(
              top: 5,
              right: 5,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: isSelected
                      ? accentColor
                      : Colors.black.withValues(alpha: 0.65),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected ? accentColor : Colors.white38,
                    width: 1.4,
                  ),
                ),
                child: isSelected
                    ? const Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: AppColors.textPrimary,
                      )
                    : null,
              ),
            ),
            if (record.isVideo)
              const Positioned(
                top: 6,
                left: 6,
                child: Icon(
                  Icons.play_circle_fill_rounded,
                  size: 16,
                  color: Colors.white70,
                ),
              ),
            Positioned(
              left: 5,
              bottom: 5,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  ByteFormatter.format(record.sizeBytes),
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
