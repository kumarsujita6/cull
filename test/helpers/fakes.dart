import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cull/data/models/media_item.dart';
import 'package:cull/data/models/review_status.dart';
import 'package:cull/data/models/session_summary.dart';
import 'package:cull/data/repositories/gallery_repository.dart';
import 'package:cull/data/repositories/review_database.dart';

/// Valid 1x1 transparent PNG so Image.memory decodes cleanly in widget tests.
final Uint8List kTestPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class FakeGalleryRepository implements GalleryRepository {
  FakeGalleryRepository({
    this.permissionStatus = GalleryPermissionStatus.granted,
    List<MediaAlbum>? albums,
    Map<String, List<MediaItem>>? mediaByAlbum,
  })  : albums = albums ?? const <MediaAlbum>[],
        mediaByAlbum = mediaByAlbum ?? <String, List<MediaItem>>{};

  GalleryPermissionStatus permissionStatus;
  List<MediaAlbum> albums;
  Map<String, List<MediaItem>> mediaByAlbum;

  Future<List<String>> Function(List<MediaItem> items)? onMoveToTrash;
  int moveToTrashCallCount = 0;
  List<MediaItem> lastTrashRequest = const <MediaItem>[];

  @override
  Future<GalleryPermissionStatus> getPermissionStatus() async =>
      permissionStatus;

  @override
  Future<GalleryPermissionStatus> requestPermission() async => permissionStatus;

  @override
  Future<void> openAppSettings() async {}

  @override
  Future<void> presentLimitedPicker() async {}

  @override
  Future<List<MediaAlbum>> getAlbums() async => albums;

  @override
  Future<List<MediaItem>> getMediaInAlbum(
    String albumId, {
    int page = 0,
    int pageSize = 60,
  }) async {
    final all = mediaByAlbum[albumId] ?? const <MediaItem>[];
    final start = page * pageSize;
    if (start >= all.length) {
      return const <MediaItem>[];
    }
    final end = (start + pageSize < all.length) ? start + pageSize : all.length;
    return all.sublist(start, end);
  }

  @override
  Future<Uint8List?> getThumbnailBytes(
    String mediaId, {
    int width = 900,
    int height = 1200,
  }) async =>
      kTestPngBytes;

  @override
  Future<File?> getMediaFile(String mediaId) async => null;

  @override
  Future<List<String>> moveToTrash(List<MediaItem> items) async {
    moveToTrashCallCount += 1;
    lastTrashRequest = List<MediaItem>.of(items);
    final handler = onMoveToTrash;
    if (handler != null) {
      return handler(items);
    }
    return items.map((item) => item.id).toList();
  }
}

class FakeReviewStore implements ReviewStore {
  final Map<String, ReviewStatus> reviewed = <String, ReviewStatus>{};
  final List<CleanupHistoryEntry> cleanupHistory = <CleanupHistoryEntry>[];

  @override
  Future<Set<String>> getKeptMediaIds() async {
    return reviewed.entries
        .where((entry) => entry.value == ReviewStatus.kept)
        .map((entry) => entry.key)
        .toSet();
  }

  @override
  Future<Set<String>> getReviewedMediaIds() async => reviewed.keys.toSet();

  @override
  Future<void> markMedia(
    String mediaId,
    ReviewStatus status,
    int sizeBytes, {
    DateTime? reviewedAt,
  }) async {
    reviewed[mediaId] = status;
  }

  @override
  Future<void> markMediaBatch(
    List<MediaItem> items,
    ReviewStatus status, {
    DateTime? reviewedAt,
  }) async {
    for (final item in items) {
      reviewed[item.id] = status;
    }
  }

  @override
  Future<void> deleteReviewedMedia(String mediaId) async {
    reviewed.remove(mediaId);
  }

  @override
  Future<void> recordCleanup({
    required int deletedCount,
    required int freedBytes,
    DateTime? completedAt,
  }) async {
    cleanupHistory.add(
      CleanupHistoryEntry(
        deletedCount: deletedCount,
        freedBytes: freedBytes,
        completedAt: completedAt ?? DateTime.now(),
      ),
    );
  }

  @override
  Future<LifetimeStats> getLifetimeStats() async {
    var cleared = 0;
    var freed = 0;
    for (final entry in cleanupHistory) {
      cleared += entry.deletedCount;
      freed += entry.freedBytes;
    }
    return LifetimeStats(totalCleared: cleared, totalFreedBytes: freed);
  }

  @override
  Future<void> resetReviewedHistory() async {
    reviewed.clear();
  }
}
