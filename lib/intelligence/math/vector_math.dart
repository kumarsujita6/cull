import 'dart:math' as math;
import 'dart:typed_data';

/// Pure-Dart vector math helpers for unit-normalized neural embeddings and
/// compact Int8 SQLite BLOB quantization (~1 byte/dimension).
abstract final class VectorMath {
  /// Returns an L2-normalized copy of [vector]. If norm is ~0, returns zeros.
  static Float32List l2Normalize(Float32List vector) {
    final n = vector.length;
    final out = Float32List(n);
    if (n == 0) {
      return out;
    }
    var sumSq = 0.0;
    for (var i = 0; i < n; i++) {
      final v = vector[i];
      if (v.isFinite) {
        sumSq += v * v;
      }
    }
    final norm = math.sqrt(sumSq);
    if (norm <= 1e-12) {
      return out;
    }
    final inv = 1.0 / norm;
    for (var i = 0; i < n; i++) {
      final v = vector[i];
      out[i] = v.isFinite ? v * inv : 0.0;
    }
    return out;
  }

  /// Quantizes a unit-length [Float32List] embedding into compact [Int8List].
  static Int8List quantizeToInt8(Float32List unitVector) {
    final out = Int8List(unitVector.length);
    for (var i = 0; i < unitVector.length; i++) {
      final scaled = (unitVector[i] * 127.0).round();
      out[i] = scaled.clamp(-127, 127);
    }
    return out;
  }

  /// L2-normalizes [raw] floats and quantizes to compact [Int8List].
  static Int8List normalizeAndQuantize(List<double> raw) {
    final floats = Float32List(raw.length);
    for (var i = 0; i < raw.length; i++) {
      floats[i] = raw[i];
    }
    return quantizeToInt8(l2Normalize(floats));
  }

  /// Reconstructs a floating-point vector from a quantized [Int8List].
  static Float32List dequantizeFromInt8(Int8List quantized) {
    final out = Float32List(quantized.length);
    for (var i = 0; i < quantized.length; i++) {
      out[i] = quantized[i] / 127.0;
    }
    return out;
  }

  /// Computes cosine similarity in `[-1.0, 1.0]` between two [Int8List] vectors.
  ///
  /// Returns `0.0` for empty, mismatched, or zero-norm vectors.
  static double cosineSimilarityInt8(Int8List a, Int8List b) {
    final n = a.length;
    if (n == 0 || n != b.length) {
      return 0.0;
    }
    var dot = 0;
    var normSqA = 0;
    var normSqB = 0;
    for (var i = 0; i < n; i++) {
      final av = a[i];
      final bv = b[i];
      dot += av * bv;
      normSqA += av * av;
      normSqB += bv * bv;
    }
    if (normSqA == 0 || normSqB == 0) {
      return 0.0;
    }
    final value = dot / math.sqrt(normSqA * normSqB);
    return value.clamp(-1.0, 1.0);
  }

  /// Computes cosine similarity in `[-1.0, 1.0]` between two [Float32List] vectors.
  static double cosineSimilarityFloat32(Float32List a, Float32List b) {
    final n = a.length;
    if (n == 0 || n != b.length) {
      return 0.0;
    }
    var dot = 0.0;
    var normSqA = 0.0;
    var normSqB = 0.0;
    for (var i = 0; i < n; i++) {
      final av = a[i];
      final bv = b[i];
      dot += av * bv;
      normSqA += av * av;
      normSqB += bv * bv;
    }
    if (normSqA <= 1e-12 || normSqB <= 1e-12) {
      return 0.0;
    }
    final value = dot / math.sqrt(normSqA * normSqB);
    return value.clamp(-1.0, 1.0);
  }

  /// Copies an [Int8List] into a fresh [Uint8List] suitable for SQLite BLOB storage.
  static Uint8List int8ToBytes(Int8List vector) {
    return Uint8List.fromList(
      vector.buffer.asUint8List(vector.offsetInBytes, vector.lengthInBytes),
    );
  }

  /// Safely decodes a SQLite BLOB [Uint8List] into a fresh [Int8List].
  static Int8List? bytesToInt8(Uint8List? bytes) {
    if (bytes == null || bytes.isEmpty) {
      return null;
    }
    final out = Int8List(bytes.length);
    final view = bytes.buffer.asInt8List(bytes.offsetInBytes, bytes.length);
    out.setAll(0, view);
    return out;
  }
}
