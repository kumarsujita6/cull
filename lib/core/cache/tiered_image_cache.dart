import 'dart:typed_data';

import '../../data/models/image_tier.dart';

/// Pure-Dart target thumbnail dimensions and JPEG encoding quality.
class ImageTargetSize {
  const ImageTargetSize({
    required this.width,
    required this.height,
    required this.quality,
  });

  final int width;
  final int height;
  final int quality;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is ImageTargetSize &&
        other.width == width &&
        other.height == height &&
        other.quality == quality;
  }

  @override
  int get hashCode => Object.hash(width, height, quality);

  @override
  String toString() => 'ImageTargetSize(${width}x$height, q=$quality)';
}

/// Pure-Dart cache key enforcing strict `(mediaId, ImageTier)` isolation.
class TieredImageKey {
  const TieredImageKey(this.mediaId, this.tier);

  final String mediaId;
  final ImageTier tier;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is TieredImageKey &&
        other.mediaId == mediaId &&
        other.tier == tier;
  }

  @override
  int get hashCode => Object.hash(mediaId, tier);

  @override
  String toString() => 'TieredImageKey($mediaId, ${tier.name})';
}

/// Computes orientation-aware HD preview dimensions.
///
/// - Portrait / square (`height >= width`): `1440x2560` (keeps tall screenshots
///   such as 1080x2241 razor-sharp).
/// - Landscape (`width > height`): `2560x1440` (caps 12MP–200MP camera frames
///   to avoid OOM).
ImageTargetSize computePreviewSize(int width, int height) {
  if (height >= width) {
    return ImageTargetSize(
      width: 1440,
      height: 2560,
      quality: ImageTier.preview.defaultQuality,
    );
  }
  return ImageTargetSize(
    width: 2560,
    height: 1440,
    quality: ImageTier.preview.defaultQuality,
  );
}

/// Computes target thumbnail dimensions & quality for a requested [tier].
ImageTargetSize computeTierTargetSize(
  ImageTier tier, {
  int width = 0,
  int height = 0,
}) {
  return switch (tier) {
    ImageTier.micro => ImageTargetSize(
        width: 256,
        height: 256,
        quality: ImageTier.micro.defaultQuality,
      ),
    ImageTier.grid => ImageTargetSize(
        width: 600,
        height: 600,
        quality: ImageTier.grid.defaultQuality,
      ),
    ImageTier.preview => computePreviewSize(width, height),
  };
}

/// Isolated bounded LRU byte cache keyed strictly by `(mediaId, ImageTier)`.
///
/// Separate per-tier LRU maps guarantee:
/// 1. A `micro` thumbnail can never satisfy or overwrite `grid` or `preview`.
/// 2. High-RAM `preview` images evict independently (max 10) without purging
///    compact `micro` thumbnails (max 80) needed for filmstrip scrubbing.
class TieredImageCache {
  TieredImageCache({
    int microMaxEntries = 80,
    int gridMaxEntries = 24,
    int previewMaxEntries = 10,
  }) : _maxEntries = <ImageTier, int>{
         ImageTier.micro: microMaxEntries,
         ImageTier.grid: gridMaxEntries,
         ImageTier.preview: previewMaxEntries,
       },
       _buckets = <ImageTier, Map<TieredImageKey, Uint8List>>{
         ImageTier.micro: <TieredImageKey, Uint8List>{},
         ImageTier.grid: <TieredImageKey, Uint8List>{},
         ImageTier.preview: <TieredImageKey, Uint8List>{},
       };

  final Map<ImageTier, int> _maxEntries;
  final Map<ImageTier, Map<TieredImageKey, Uint8List>> _buckets;

  int maxEntriesFor(ImageTier tier) => _maxEntries[tier]!;

  int lengthFor(ImageTier tier) => _buckets[tier]!.length;

  int get totalLength =>
      _buckets.values.fold<int>(0, (sum, map) => sum + map.length);

  Uint8List? get(String mediaId, ImageTier tier) {
    final bucket = _buckets[tier]!;
    final key = TieredImageKey(mediaId, tier);
    final bytes = bucket.remove(key);
    if (bytes != null) {
      // Promote to MRU position.
      bucket[key] = bytes;
    }
    return bytes;
  }

  /// Non-promoting read check (useful for debugging/tests).
  bool contains(String mediaId, ImageTier tier) {
    return _buckets[tier]!.containsKey(TieredImageKey(mediaId, tier));
  }

  void put(String mediaId, ImageTier tier, Uint8List bytes) {
    if (bytes.isEmpty) {
      return;
    }
    final bucket = _buckets[tier]!;
    final maxEntries = _maxEntries[tier]!;
    if (maxEntries <= 0) {
      return;
    }
    final key = TieredImageKey(mediaId, tier);
    bucket.remove(key);
    bucket[key] = bytes;
    while (bucket.length > maxEntries) {
      bucket.remove(bucket.keys.first);
    }
  }

  void removeIds(Iterable<String> mediaIds) {
    for (final id in mediaIds) {
      for (final tier in ImageTier.values) {
        _buckets[tier]!.remove(TieredImageKey(id, tier));
      }
    }
  }

  void clearTier(ImageTier tier) {
    _buckets[tier]!.clear();
  }

  void clear() {
    for (final bucket in _buckets.values) {
      bucket.clear();
    }
  }
}
