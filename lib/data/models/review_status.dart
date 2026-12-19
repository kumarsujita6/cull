enum ReviewStatus {
  kept('kept'),
  trashed('trashed');

  const ReviewStatus(this.dbValue);

  final String dbValue;

  static ReviewStatus fromDbValue(String value) {
    return switch (value) {
      'kept' => ReviewStatus.kept,
      'trashed' => ReviewStatus.trashed,
      _ => throw ArgumentError.value(value, 'value', 'Unknown ReviewStatus'),
    };
  }
}

enum GalleryPermissionStatus {
  unknown,
  granted,
  limited,
  denied,
  permanentlyDenied,
}

extension GalleryPermissionStatusX on GalleryPermissionStatus {
  bool get hasMediaAccess =>
      this == GalleryPermissionStatus.granted ||
      this == GalleryPermissionStatus.limited;
}
