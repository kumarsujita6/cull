import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../deck_controller.dart';

class MediaThumbnail extends StatefulWidget {
  const MediaThumbnail({
    required this.mediaId,
    required this.thumbnailCache,
    this.width = 900,
    this.height = 1200,
    this.fit = BoxFit.cover,
    super.key,
  });

  final String mediaId;
  final ThumbnailCache thumbnailCache;
  final int width;
  final int height;
  final BoxFit fit;

  @override
  State<MediaThumbnail> createState() => _MediaThumbnailState();
}

class _MediaThumbnailState extends State<MediaThumbnail> {
  Uint8List? _bytes;
  bool _failed = false;
  String? _activeId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant MediaThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId ||
        oldWidget.thumbnailCache != widget.thumbnailCache) {
      _load();
    }
  }

  void _load() {
    final id = widget.mediaId;
    _activeId = id;
    final cached = widget.thumbnailCache.getCached(id);
    if (cached != null) {
      _bytes = cached;
      _failed = false;
      return;
    }

    _bytes = null;
    _failed = false;
    unawaited(
      widget.thumbnailCache
          .load(id, width: widget.width, height: widget.height)
          .then((loaded) {
            if (!mounted || _activeId != id) {
              return;
            }
            setState(() {
              _bytes = loaded;
              _failed = loaded == null;
            });
          }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes != null) {
      return Image.memory(
        bytes,
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => _placeholder(failed: true),
      );
    }
    return _placeholder(failed: _failed);
  }

  Widget _placeholder({required bool failed}) {
    return ColoredBox(
      color: AppColors.surfaceElevated,
      child: Center(
        child: Icon(
          failed ? Icons.broken_image_outlined : Icons.photo_outlined,
          size: 28,
          color: AppColors.textMuted.withValues(alpha: failed ? 0.8 : 0.45),
        ),
      ),
    );
  }
}
