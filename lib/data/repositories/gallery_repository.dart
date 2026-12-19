import 'dart:collection';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/cache/tiered_image_cache.dart';
import '../models/image_tier.dart';
import '../models/media_item.dart';
import '../models/review_status.dart';

class TrashUnsupportedException implements Exception {
  const TrashUnsupportedException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class GalleryRepository {
  Future<GalleryPermissionStatus> getPermissionStatus();

  Future<GalleryPermissionStatus> requestPermission();

  Future<void> openAppSettings();

  Future<void> presentLimitedPicker();

  Future<List<MediaAlbum>> getAlbums();

  Future<List<MediaItem>> getMediaInAlbum(
    String albumId, {
    int page = 0,
    int pageSize = 60,
  });

  Future<Uint8List?> getThumbnailBytes(
    String mediaId, {
    int width = 900,
    int height = 1200,
    int quality = 85,
  });

  /// Loads image bytes sized specifically for [tier] using orientation-aware
  /// dimensions and caches them under `(mediaId, tier)`.
  Future<Uint8List?> getTieredImageBytes(
    String mediaId, {
    required ImageTier tier,
    int originalWidth = 0,
    int originalHeight = 0,
  });

  Future<File?> getMediaFile(String mediaId);

  /// Moves staged items to Android's 30-day Recycle Bin in a single native batch call.
  /// Returns the IDs confirmed trashed by the OS (empty if user cancelled/denied).
  Future<List<String>> moveToTrash(List<MediaItem> items);
}

class PhotoManagerGalleryRepository implements GalleryRepository {
  PhotoManagerGalleryRepository({TieredImageCache? imageCache})
    : _imageCache = imageCache ?? TieredImageCache();

  static const int _maxCachedAssets = 300;

  final TieredImageCache _imageCache;
  final Map<String, AssetPathEntity> _albumCache = <String, AssetPathEntity>{};
  final LinkedHashMap<String, AssetEntity> _assetCache =
      LinkedHashMap<String, AssetEntity>();
  int _deniedAttempts = 0;

  void _cacheAsset(AssetEntity entity) {
    _assetCache.remove(entity.id);
    _assetCache[entity.id] = entity;
    while (_assetCache.length > _maxCachedAssets) {
      _assetCache.remove(_assetCache.keys.first);
    }
  }

  static const PermissionRequestOption _permissionOption =
      PermissionRequestOption(
    androidPermission: AndroidPermission(
      type: RequestType.common,
      mediaLocation: false,
    ),
  );

  static final FilterOptionGroup _newestFirstFilter = FilterOptionGroup(
    orders: const <OrderOption>[
      OrderOption(type: OrderOptionType.createDate, asc: false),
    ],
  );

  GalleryPermissionStatus _mapPermissionState(
    PermissionState state, {
    required bool fromRequest,
  }) {
    switch (state) {
      case PermissionState.authorized:
        _deniedAttempts = 0;
        return GalleryPermissionStatus.granted;
      case PermissionState.limited:
        _deniedAttempts = 0;
        return GalleryPermissionStatus.limited;
      case PermissionState.restricted:
        return GalleryPermissionStatus.permanentlyDenied;
      case PermissionState.denied:
        if (fromRequest) {
          _deniedAttempts += 1;
        }
        return _deniedAttempts >= 2
            ? GalleryPermissionStatus.permanentlyDenied
            : GalleryPermissionStatus.denied;
      case PermissionState.notDetermined:
        return GalleryPermissionStatus.unknown;
    }
  }

  @override
  Future<GalleryPermissionStatus> getPermissionStatus() async {
    final state = await PhotoManager.getPermissionState(
      requestOption: _permissionOption,
    );
    return _mapPermissionState(state, fromRequest: false);
  }

  @override
  Future<GalleryPermissionStatus> requestPermission() async {
    final state = await PhotoManager.requestPermissionExtend(
      requestOption: _permissionOption,
    );
    return _mapPermissionState(state, fromRequest: true);
  }

  @override
  Future<void> openAppSettings() {
    return PhotoManager.openSetting();
  }

  @override
  Future<void> presentLimitedPicker() {
    return PhotoManager.presentLimited(type: RequestType.common);
  }

  @override
  Future<List<MediaAlbum>> getAlbums() async {
    final paths = await PhotoManager.getAssetPathList(
      hasAll: true,
      type: RequestType.common,
      filterOption: _newestFirstFilter,
    );

    final albums = <MediaAlbum>[];
    _albumCache.clear();

    for (final path in paths) {
      final count = await path.assetCountAsync;
      if (count == 0 && !path.isAll) {
        continue;
      }
      _albumCache[path.id] = path;
      albums.add(
        MediaAlbum(
          id: path.id,
          name: path.name,
          assetCount: count,
          isAll: path.isAll,
        ),
      );
    }

    albums.sort(_compareAlbums);
    return albums;
  }

  static int _compareAlbums(MediaAlbum a, MediaAlbum b) {
    final rankCompare = _categoryRank(a.category).compareTo(
      _categoryRank(b.category),
    );
    if (rankCompare != 0) {
      return rankCompare;
    }
    final countCompare = b.assetCount.compareTo(a.assetCount);
    if (countCompare != 0) {
      return countCompare;
    }
    return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
  }

  static int _categoryRank(AlbumCategory category) {
    return switch (category) {
      AlbumCategory.all => 0,
      AlbumCategory.screenshots => 1,
      AlbumCategory.whatsapp => 2,
      AlbumCategory.camera => 3,
      AlbumCategory.other => 4,
    };
  }

  @override
  Future<List<MediaItem>> getMediaInAlbum(
    String albumId, {
    int page = 0,
    int pageSize = 60,
  }) async {
    var path = _albumCache[albumId];
    if (path == null) {
      await getAlbums();
      path = _albumCache[albumId];
      if (path == null) {
        return const <MediaItem>[];
      }
    }

    final entities = await path.getAssetListPaged(
      page: page,
      size: pageSize,
      type: RequestType.common,
    );

    final items = <MediaItem>[];
    const chunkSize = 12;
    for (var start = 0; start < entities.length; start += chunkSize) {
      final end = (start + chunkSize < entities.length)
          ? start + chunkSize
          : entities.length;
      final chunk = entities.sublist(start, end);
      final converted = await Future.wait(
        chunk.map((entity) async {
          _cacheAsset(entity);
          int sizeBytes = 0;
          try {
            sizeBytes = await entity.fileSize;
          } on PlatformException {
            sizeBytes = 0;
          }
          return MediaItem(
            id: entity.id,
            sizeBytes: sizeBytes,
            width: entity.orientatedWidth,
            height: entity.orientatedHeight,
            createdAt: entity.createDateTime,
            modifiedAt: entity.modifiedDateTime,
            albumId: albumId,
            albumName: entity.relativePath ?? path!.name,
            title: entity.title,
            isVideo: entity.type == AssetType.video,
            durationSeconds: entity.duration,
          );
        }),
      );
      items.addAll(converted);
    }

    return items;
  }

  Future<AssetEntity?> _resolveEntity(String mediaId) async {
    final cached = _assetCache.remove(mediaId);
    if (cached != null) {
      _assetCache[mediaId] = cached;
      return cached;
    }
    final fetched = await AssetEntity.fromId(mediaId);
    if (fetched != null) {
      _cacheAsset(fetched);
    }
    return fetched;
  }

  @override
  Future<Uint8List?> getThumbnailBytes(
    String mediaId, {
    int width = 900,
    int height = 1200,
    int quality = 85,
  }) async {
    final entity = await _resolveEntity(mediaId);
    if (entity == null) {
      return null;
    }
    return entity.thumbnailDataWithSize(
      ThumbnailSize(width, height),
      quality: quality,
    );
  }

  @override
  Future<Uint8List?> getTieredImageBytes(
    String mediaId, {
    required ImageTier tier,
    int originalWidth = 0,
    int originalHeight = 0,
  }) async {
    final cached = _imageCache.get(mediaId, tier);
    if (cached != null) {
      return cached;
    }
    final entity = await _resolveEntity(mediaId);
    if (entity == null) {
      return null;
    }
    final resolvedWidth =
        originalWidth > 0 ? originalWidth : entity.orientatedWidth;
    final resolvedHeight =
        originalHeight > 0 ? originalHeight : entity.orientatedHeight;
    final target = computeTierTargetSize(
      tier,
      width: resolvedWidth,
      height: resolvedHeight,
    );
    final bytes = await entity.thumbnailDataWithSize(
      ThumbnailSize(target.width, target.height),
      quality: target.quality,
    );
    if (bytes != null && bytes.isNotEmpty) {
      _imageCache.put(mediaId, tier, bytes);
    }
    return bytes;
  }

  @override
  Future<File?> getMediaFile(String mediaId) async {
    final entity = await _resolveEntity(mediaId);
    if (entity == null) {
      return null;
    }
    return entity.file;
  }

  @override
  Future<List<String>> moveToTrash(List<MediaItem> items) async {
    if (items.isEmpty) {
      return const <String>[];
    }

    final entities = <AssetEntity>[];
    for (final item in items) {
      final entity = await _resolveEntity(item.id);
      if (entity != null) {
        entities.add(entity);
      }
    }

    if (entities.isEmpty) {
      return const <String>[];
    }

    try {
      final trashedIds = await PhotoManager.editor.android.moveToTrash(
        entities,
      );
      for (final id in trashedIds) {
        _assetCache.remove(id);
      }
      _imageCache.removeIds(trashedIds);
      return trashedIds;
    } on PlatformException catch (error) {
      final codeAndMessage = '${error.code} ${error.message ?? ''}'
          .toLowerCase();
      if (codeAndMessage.contains('29 or lower') ||
          codeAndMessage.contains('unsupported')) {
        throw const TrashUnsupportedException(
          'Batch Recycle Bin requires Android 11 or newer. Your photos remain safely staged.',
        );
      }
      rethrow;
    }
  }
}
