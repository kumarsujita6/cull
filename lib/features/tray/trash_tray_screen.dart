import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/byte_formatter.dart';
import '../../data/models/image_tier.dart';
import '../../data/models/media_item.dart';
import '../deck/deck_controller.dart';
import 'round_complete_sheet.dart';

class TrashTrayScreen extends ConsumerWidget {
  const TrashTrayScreen({super.key});

  Future<void> _handleCommitTrash(BuildContext context, WidgetRef ref) async {
    unawaited(HapticFeedback.mediumImpact());
    final controller = ref.read(deckControllerProvider.notifier);
    final result = await controller.commitTrash();

    if (!context.mounted) {
      return;
    }

    if (result.didTrashAny) {
      ref.read(thumbnailCacheProvider).removeIds(result.trashedIds);
    }

    final messenger = ScaffoldMessenger.of(context);
    if (result.unsupported) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            result.errorMessage ??
                'Batch Recycle Bin requires Android 11 or newer.',
          ),
        ),
      );
      return;
    }

    if (result.errorMessage != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(result.errorMessage!)),
      );
      return;
    }

    if (result.cancelled) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'No photos moved. Your Trash Tray is still safe.',
          ),
        ),
      );
      return;
    }

    final summary = result.summary;
    if (summary != null) {
      await RoundCompleteSheet.show(context, summary);
      if (context.mounted && result.remainingCount == 0) {
        Navigator.of(context).pop();
      }
    }
  }

  void _rescueItem(BuildContext context, WidgetRef ref, MediaItem item) {
    unawaited(HapticFeedback.selectionClick());
    ref.read(deckControllerProvider.notifier).rescueFromTray(item);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          duration: Duration(milliseconds: 1400),
          content: Text('Rescued back to top of deck'),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(deckControllerProvider);
    final cache = ref.watch(thumbnailCacheProvider);
    final tray = state.trashTray;
    final count = tray.length;
    final stagedLabel = ByteFormatter.format(state.stagedBytes);
    final noun = count == 1 ? 'Photo' : 'Photos';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.overlayStyle,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Trash Tray',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: AppColors.textPrimary,
                ),
              ),
              Text(
                count == 0
                    ? 'Nothing staged yet'
                    : '$count ${count == 1 ? 'item' : 'items'} • $stagedLabel reclaimable',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w400,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        body: tray.isEmpty
            ? _EmptyTrayView(
                onBack: () => Navigator.of(context).pop(),
              )
            : Column(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: const Row(
                        children: <Widget>[
                          Icon(
                            Icons.restore_from_trash_rounded,
                            size: 16,
                            color: AppColors.textSecondary,
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Tap any photo to rescue it back to the deck.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        crossAxisSpacing: 6,
                        mainAxisSpacing: 6,
                        childAspectRatio: 0.85,
                      ),
                      itemCount: tray.length,
                      itemBuilder: (context, index) {
                        final item = tray[index];
                        return _TrayThumbnailTile(
                          key: ValueKey<String>('tray-item-${item.id}'),
                          item: item,
                          thumbnailCache: cache,
                          onTap: () => _rescueItem(context, ref, item),
                        );
                      },
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    decoration: const BoxDecoration(
                      color: AppColors.background,
                      border: Border(
                        top: BorderSide(color: AppColors.borderSubtle),
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: ElevatedButton(
                          onPressed: state.isCommittingTrash
                              ? null
                              : () => _handleCommitTrash(context, ref),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.trash,
                            foregroundColor: AppColors.textPrimary,
                            disabledBackgroundColor:
                                AppColors.trash.withValues(alpha: 0.45),
                            disabledForegroundColor: AppColors.textPrimary,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(27),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                            ),
                          ),
                          child: state.isCommittingTrash
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: AppColors.textPrimary,
                                  ),
                                )
                              : Text(
                                  'Move $count $noun to Recycle Bin ($stagedLabel)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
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

class _TrayThumbnailTile extends StatefulWidget {
  const _TrayThumbnailTile({
    required this.item,
    required this.thumbnailCache,
    required this.onTap,
    super.key,
  });

  final MediaItem item;
  final ThumbnailCache thumbnailCache;
  final VoidCallback onTap;

  @override
  State<_TrayThumbnailTile> createState() => _TrayThumbnailTileState();
}

class _TrayThumbnailTileState extends State<_TrayThumbnailTile> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _TrayThumbnailTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _load();
    }
  }

  void _load() {
    final id = widget.item.id;
    final cached = widget.thumbnailCache.getCached(id, tier: ImageTier.micro);
    if (cached != null) {
      _bytes = cached;
      return;
    }
    _bytes = null;
    unawaited(
      widget.thumbnailCache.load(id, tier: ImageTier.micro).then((loaded) {
        if (!mounted || widget.item.id != id) {
          return;
        }
        setState(() {
          _bytes = loaded;
        });
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (bytes != null)
              Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
              )
            else
              const ColoredBox(
                color: AppColors.surfaceElevated,
                child: Icon(
                  Icons.photo_outlined,
                  size: 24,
                  color: AppColors.textMuted,
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            if (widget.item.isVideo)
              const Positioned(
                top: 6,
                left: 6,
                child: Icon(
                  Icons.play_circle_fill_rounded,
                  size: 18,
                  color: Colors.white70,
                ),
              ),
            Positioned(
              top: 6,
              right: 6,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white24),
                ),
                child: const Icon(
                  Icons.undo_rounded,
                  size: 13,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Positioned(
              left: 6,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  ByteFormatter.format(widget.item.sizeBytes),
                  style: const TextStyle(
                    fontSize: 10.5,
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

class _EmptyTrayView extends StatelessWidget {
  const _EmptyTrayView({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.border),
              ),
              child: const Icon(
                Icons.delete_outline_rounded,
                size: 32,
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Trash Tray is empty',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Swipe left on photos to stage them here for one-tap cleanup.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 22),
            OutlinedButton(
              onPressed: onBack,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                side: const BorderSide(color: AppColors.border),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
              child: const Text('Back to Deck'),
            ),
          ],
        ),
      ),
    );
  }
}
