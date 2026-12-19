import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/byte_formatter.dart';
import '../../../data/models/image_tier.dart';
import '../../../data/models/media_item.dart';
import '../deck_controller.dart';

class PhotoZoomModal extends ConsumerStatefulWidget {
  const PhotoZoomModal({
    required this.item,
    super.key,
  });

  final MediaItem item;

  static Future<void> show(BuildContext context, MediaItem item) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close photo preview',
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, _, _) => PhotoZoomModal(item: item),
      transitionBuilder: (context, animation, _, child) {
        return FadeTransition(opacity: animation, child: child);
      },
    );
  }

  @override
  ConsumerState<PhotoZoomModal> createState() => _PhotoZoomModalState();
}

class _PhotoZoomModalState extends ConsumerState<PhotoZoomModal> {
  final TransformationController _transformController =
      TransformationController();
  File? _fullFile;
  Uint8List? _fallbackBytes;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadMedia();
  }

  Future<void> _loadMedia() async {
    final gallery = ref.read(galleryRepositoryProvider);
    final cache = ref.read(thumbnailCacheProvider);

    final cachedPreview = cache.getCached(
      widget.item.id,
      tier: ImageTier.preview,
    );
    final placeholder =
        cachedPreview ?? cache.getBestPlaceholder(widget.item.id);
    if (placeholder != null && mounted) {
      setState(() {
        _fallbackBytes = placeholder;
      });
    }

    if (!widget.item.isVideo) {
      try {
        final file = await gallery.getMediaFile(widget.item.id);
        if (mounted && file != null) {
          setState(() {
            _fullFile = file;
            _isLoading = false;
          });
          return;
        }
      } catch (_) {
        // Fall through to HD orientation-aware preview fallback.
      }
    }

    final hiResBytes = await cache.load(
      widget.item.id,
      tier: ImageTier.preview,
      originalWidth: widget.item.width,
      originalHeight: widget.item.height,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _fallbackBytes = hiResBytes ?? _fallbackBytes;
      _isLoading = false;
    });
  }

  void _handleDoubleTap() {
    if (_transformController.value != Matrix4.identity()) {
      _transformController.value = Matrix4.identity();
    } else {
      _transformController.value = Matrix4.diagonal3Values(2.5, 2.5, 1);
    }
  }

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: GestureDetector(
                onDoubleTap: _handleDoubleTap,
                child: InteractiveViewer(
                  transformationController: _transformController,
                  minScale: 1,
                  maxScale: 5,
                  clipBehavior: Clip.none,
                  child: Center(child: _buildContent()),
                ),
              ),
            ),
            Positioned(
              top: 12,
              right: 16,
              child: Material(
                color: AppColors.surface.withValues(alpha: 0.85),
                shape: const CircleBorder(
                  side: BorderSide(color: AppColors.border),
                ),
                child: IconButton(
                  tooltip: 'Close',
                  icon: const Icon(
                    Icons.close_rounded,
                    color: AppColors.textPrimary,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ),
            if (item.isVideo)
              Positioned(
                top: 18,
                left: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface.withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(
                        Icons.videocam_rounded,
                        size: 16,
                        color: AppColors.textPrimary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Video • ${item.formattedDuration}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              left: 20,
              right: 20,
              bottom: 18,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface.withValues(alpha: 0.86),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    '${item.formattedDate}  •  ${item.resolutionLabel}  •  '
                    '${ByteFormatter.format(item.sizeBytes)}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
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

  Widget _buildContent() {
    if (_fullFile != null) {
      return Image.file(
        _fullFile!,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => _buildFallback(),
      );
    }
    return _buildFallback();
  }

  Widget _buildFallback() {
    final bytes = _fallbackBytes;
    if (bytes != null) {
      return Image.memory(
        bytes,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
      );
    }
    if (_isLoading) {
      return const SizedBox(
        width: 28,
        height: 28,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: AppColors.textSecondary,
        ),
      );
    }
    return const Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(
          Icons.broken_image_outlined,
          size: 42,
          color: AppColors.textMuted,
        ),
        SizedBox(height: 10),
        Text(
          'Preview unavailable',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
        ),
      ],
    );
  }
}
