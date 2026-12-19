abstract final class ByteFormatter {
  static const int _kb = 1024;
  static const int _mb = _kb * 1024;
  static const int _gb = _mb * 1024;
  static const int _tb = _gb * 1024;

  /// Formats a byte count into a concise human-readable label (B, KB, MB, GB, TB).
  static String format(int bytes) {
    if (bytes <= 0) {
      return '0 B';
    }
    if (bytes < _kb) {
      return '$bytes B';
    }
    if (bytes < _mb) {
      return '${(bytes / _kb).toStringAsFixed(1)} KB';
    }
    if (bytes < _gb) {
      return '${(bytes / _mb).toStringAsFixed(1)} MB';
    }
    if (bytes < _tb) {
      return '${(bytes / _gb).toStringAsFixed(2)} GB';
    }
    return '${(bytes / _tb).toStringAsFixed(2)} TB';
  }
}
