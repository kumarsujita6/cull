import 'dart:typed_data';

import 'package:cull/core/cache/tiered_image_cache.dart';
import 'package:cull/data/models/image_tier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TieredImageCache', () {
    test('strictly isolates (mediaId, ImageTier) keys', () {
      final cache = TieredImageCache();
      final microBytes = Uint8List.fromList(const <int>[1, 2, 3]);
      final gridBytes = Uint8List.fromList(const <int>[4, 5, 6]);
      final previewBytes = Uint8List.fromList(const <int>[7, 8, 9]);

      cache.put('photo-1', ImageTier.micro, microBytes);
      expect(cache.get('photo-1', ImageTier.micro), microBytes);
      expect(cache.get('photo-1', ImageTier.grid), isNull);
      expect(cache.get('photo-1', ImageTier.preview), isNull);

      cache.put('photo-1', ImageTier.grid, gridBytes);
      cache.put('photo-1', ImageTier.preview, previewBytes);

      expect(cache.get('photo-1', ImageTier.micro), microBytes);
      expect(cache.get('photo-1', ImageTier.grid), gridBytes);
      expect(cache.get('photo-1', ImageTier.preview), previewBytes);

      // Overwriting micro never touches grid or preview.
      final microUpdated = Uint8List.fromList(const <int>[99]);
      cache.put('photo-1', ImageTier.micro, microUpdated);
      expect(cache.get('photo-1', ImageTier.micro), microUpdated);
      expect(cache.get('photo-1', ImageTier.grid), gridBytes);
      expect(cache.get('photo-1', ImageTier.preview), previewBytes);
    });

    test('computes orientation-aware HD preview dimensions', () {
      final portrait = computePreviewSize(1080, 2241);
      expect(portrait.width, 1440);
      expect(portrait.height, 2560);
      expect(portrait.quality, 92);

      final landscape = computePreviewSize(4000, 3000);
      expect(landscape.width, 2560);
      expect(landscape.height, 1440);
      expect(landscape.quality, 92);

      final square = computePreviewSize(1080, 1080);
      expect(square.width, 1440);
      expect(square.height, 2560);
      expect(square.quality, 92);

      final micro = computeTierTargetSize(ImageTier.micro, width: 4000, height: 3000);
      expect(micro.width, 256);
      expect(micro.height, 256);
      expect(micro.quality, 75);

      final grid = computeTierTargetSize(ImageTier.grid, width: 4000, height: 3000);
      expect(grid.width, 600);
      expect(grid.height, 600);
      expect(grid.quality, 85);
    });

    test('enforces separate LRU eviction bounds per tier', () {
      final cache = TieredImageCache();

      for (var i = 0; i < 100; i++) {
        cache.put('m$i', ImageTier.micro, Uint8List.fromList(<int>[i]));
      }
      for (var i = 0; i < 40; i++) {
        cache.put('g$i', ImageTier.grid, Uint8List.fromList(<int>[i]));
      }
      for (var i = 0; i < 20; i++) {
        cache.put('p$i', ImageTier.preview, Uint8List.fromList(<int>[i]));
      }

      expect(cache.lengthFor(ImageTier.micro), 80);
      expect(cache.lengthFor(ImageTier.grid), 24);
      expect(cache.lengthFor(ImageTier.preview), 10);

      // Oldest entries were evicted, newest retained.
      expect(cache.contains('m0', ImageTier.micro), isFalse);
      expect(cache.contains('m19', ImageTier.micro), isFalse);
      expect(cache.contains('m20', ImageTier.micro), isTrue);
      expect(cache.contains('m99', ImageTier.micro), isTrue);

      expect(cache.contains('g15', ImageTier.grid), isFalse);
      expect(cache.contains('g16', ImageTier.grid), isTrue);

      expect(cache.contains('p9', ImageTier.preview), isFalse);
      expect(cache.contains('p10', ImageTier.preview), isTrue);

      // Accessing p10 promotes it to MRU so p11 gets evicted instead on next insert.
      expect(cache.get('p10', ImageTier.preview), isNotNull);
      cache.put('p999', ImageTier.preview, Uint8List.fromList(const <int>[7]));
      expect(cache.contains('p10', ImageTier.preview), isTrue);
      expect(cache.contains('p11', ImageTier.preview), isFalse);
      // Preview eviction never affects micro or grid tiers.
      expect(cache.lengthFor(ImageTier.micro), 80);
      expect(cache.lengthFor(ImageTier.grid), 24);
    });
  });
}
