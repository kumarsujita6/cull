import 'package:flutter/foundation.dart';

enum AlbumCategory {
  all,
  screenshots,
  whatsapp,
  camera,
  other,
}

@immutable
class MediaAlbum {
  const MediaAlbum({
    required this.id,
    required this.name,
    required this.assetCount,
    this.isAll = false,
  });

  final String id;
  final String name;
  final int assetCount;
  final bool isAll;

  AlbumCategory get category {
    if (isAll) {
      return AlbumCategory.all;
    }
    final normalized = name.toLowerCase();
    if (normalized.contains('screenshot')) {
      return AlbumCategory.screenshots;
    }
    if (normalized.contains('whatsapp')) {
      return AlbumCategory.whatsapp;
    }
    if (normalized == 'camera' || normalized == 'dcim') {
      return AlbumCategory.camera;
    }
    return AlbumCategory.other;
  }

  String get displayName => isAll ? 'All Photos' : name;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is MediaAlbum &&
        other.id == id &&
        other.name == name &&
        other.assetCount == assetCount &&
        other.isAll == isAll;
  }

  @override
  int get hashCode => Object.hash(id, name, assetCount, isAll);
}

@immutable
class MediaItem {
  const MediaItem({
    required this.id,
    required this.sizeBytes,
    required this.width,
    required this.height,
    required this.createdAt,
    required this.albumId,
    this.title,
    this.isVideo = false,
    this.durationSeconds = 0,
  });

  final String id;
  final int sizeBytes;
  final int width;
  final int height;
  final DateTime createdAt;
  final String albumId;
  final String? title;
  final bool isVideo;
  final int durationSeconds;

  String get resolutionLabel {
    if (width <= 0 || height <= 0) {
      return isVideo ? 'Video' : 'Unknown';
    }
    return '${width}x$height';
  }

  String get formattedDate {
    const months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final month = months[createdAt.month - 1];
    return '$month ${createdAt.day}, ${createdAt.year}';
  }

  String get formattedDuration {
    if (durationSeconds <= 0) {
      return '0:00';
    }
    final minutes = durationSeconds ~/ 60;
    final seconds = durationSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is MediaItem &&
        other.id == id &&
        other.sizeBytes == sizeBytes &&
        other.width == width &&
        other.height == height &&
        other.createdAt == createdAt &&
        other.albumId == albumId &&
        other.title == title &&
        other.isVideo == isVideo &&
        other.durationSeconds == durationSeconds;
  }

  @override
  int get hashCode => Object.hash(
        id,
        sizeBytes,
        width,
        height,
        createdAt,
        albumId,
        title,
        isVideo,
        durationSeconds,
      );
}
