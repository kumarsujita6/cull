import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/image_tier.dart';
import '../deck_controller.dart';

/// Zero-flicker tier-aware media image widget with progressive placeholder swap.
///
/// For `ImageTier.preview`, any already-cached `micro` bytes are painted
/// immediately while orientation-aware HD `preview` bytes load asynchronously.
/// Every async completion is guarded by a monotonic request token + active ID
/// and tier check so fast scrubbing never paints stale frames.
class MediaThumbnail extends StatefulWidget {
  const MediaThumbnail({
    required this.mediaId,
    required this.thumbnailCache,
    this.tier = ImageTier.preview,
    this.originalWidth = 0,
    this.originalHeight = 0,
    this.progressive,
    this.fit = BoxFit.cover,
    super.key,
  });

  final String mediaId;
  final ThumbnailCache thumbnailCache;
  final ImageTier tier;
  final int originalWidth;
  final int originalHeight;
  final bool? progressive;
  final BoxFit fit;

  @override
  State<MediaThumbnail> createState() => _MediaThumbnailState();
}

class _MediaThumbnailState extends State<MediaThumbnail> {
  Uint8List? _bytes;
  bool _failed = false;
  String? _activeId;
  ImageTier? _activeTier;
  int _requestToken = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant MediaThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId ||
        oldWidget.tier != widget.tier ||
        oldWidget.originalWidth != widget.originalWidth ||
        oldWidget.originalHeight != widget.originalHeight ||
        oldWidget.thumbnailCache != widget.thumbnailCache) {
      _load();
    }
  }

  void _load() {
    final id = widget.mediaId;
    final tier = widget.tier;
    final token = ++_requestToken;
    _activeId = id;
    _activeTier = tier;

    final exactCached = widget.thumbnailCache.getCached(id, tier: tier);
    if (exactCached != null) {
      _bytes = exactCached;
      _failed = false;
      return;
    }

    final useProgressive = widget.progressive ?? (tier != ImageTier.micro);
    Uint8List? placeholder;
    if (useProgressive) {
      placeholder = widget.thumbnailCache.getBestPlaceholder(id);
    }

    _bytes = placeholder;
    _failed = false;

    unawaited(
      widget.thumbnailCache
          .load(
            id,
            tier: tier,
            originalWidth: widget.originalWidth,
            originalHeight: widget.originalHeight,
          )
          .then((loaded) {
            if (!mounted ||
                _requestToken != token ||
                _activeId != id ||
                _activeTier != tier) {
              return;
            }
            setState(() {
              if (loaded != null && loaded.isNotEmpty) {
                _bytes = loaded;
                _failed = false;
              } else {
                _failed = _bytes == null;
              }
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
