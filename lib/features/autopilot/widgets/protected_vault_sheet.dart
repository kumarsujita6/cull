import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/byte_formatter.dart';
import '../../../data/models/image_tier.dart';
import '../../../data/models/media_item.dart';
import '../../../intelligence/models/autopilot_plan.dart';
import '../../deck/deck_controller.dart';
import '../../deck/widgets/media_thumbnail.dart';
import '../../deck/widgets/photo_zoom_modal.dart';

/// Modal bottom sheet inspecting AI-shielded documents, portraits, pets, and
/// best picks locked in Zone 3 (Protected Vault).
class ProtectedVaultSheet extends StatelessWidget {
  const ProtectedVaultSheet({
    required this.summary,
    required this.mediaById,
    required this.thumbnailCache,
    super.key,
  });

  final ProtectedSummary summary;
  final Map<String, MediaItem> mediaById;
  final ThumbnailCache thumbnailCache;

  static Future<void> show(
    BuildContext context, {
    required ProtectedSummary summary,
    required Map<String, MediaItem> mediaById,
    required ThumbnailCache thumbnailCache,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (_) => ProtectedVaultSheet(
        summary: summary,
        mediaById: mediaById,
        thumbnailCache: thumbnailCache,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.78;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const SizedBox(height: 12),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.shield_rounded,
                        size: 20,
                        color: AppColors.keep,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${summary.totalCount} Photos Locked Safe',
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        ByteFormatter.format(summary.totalBytes),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Protected by AI Document Shield, Pet & Portrait detection, '
                    'and Best Pick crowning. Tap any photo for crisp HD zoom.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      if (summary.documentCount > 0)
                        _CountChip(
                          label: 'Documents',
                          count: summary.documentCount,
                        ),
                      if (summary.portraitCount > 0)
                        _CountChip(
                          label: 'Portraits',
                          count: summary.portraitCount,
                        ),
                      if (summary.petCount > 0)
                        _CountChip(
                          label: 'Pets',
                          count: summary.petCount,
                        ),
                      if (summary.bestPickCount > 0)
                        _CountChip(
                          label: 'Best Picks',
                          count: summary.bestPickCount,
                        ),
                      if (summary.otherProtectedCount > 0)
                        _CountChip(
                          label: 'Safe Frames',
                          count: summary.otherProtectedCount,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(color: AppColors.borderSubtle),
            if (summary.items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Text(
                    'No protected items scanned yet.',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              )
            else
              Flexible(
                child: GridView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 6,
                    mainAxisSpacing: 6,
                    childAspectRatio: 0.88,
                  ),
                  itemCount: summary.items.length,
                  itemBuilder: (context, index) {
                    final record = summary.items[index];
                    final media = mediaById[record.id];
                    final label = record.analysis.badgeLabel;
                    return GestureDetector(
                      onTap: media != null
                          ? () => PhotoZoomModal.show(context, media)
                          : null,
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.keep.withValues(alpha: 0.35),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            MediaThumbnail(
                              mediaId: record.id,
                              thumbnailCache: thumbnailCache,
                              tier: ImageTier.micro,
                              progressive: false,
                              fit: BoxFit.cover,
                            ),
                            if (label.isNotEmpty)
                              Positioned(
                                left: 4,
                                right: 4,
                                bottom: 4,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.72),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.keep,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({
    required this.label,
    required this.count,
  });

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.keep.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.keep.withValues(alpha: 0.35)),
      ),
      child: Text(
        '$label: $count',
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: AppColors.keep,
        ),
      ),
    );
  }
}
