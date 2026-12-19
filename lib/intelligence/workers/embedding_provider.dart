import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import '../math/color_grid_descriptor.dart';
import '../math/vector_math.dart';

enum EmbeddingEngineStatus {
  uninitialized('Initializing…'),
  tfliteMobileNetV3('MobileNetV3-Small (TFLite)'),
  liteFallback('Lite Fallback');

  const EmbeddingEngineStatus(this.label);

  final String label;
}

abstract class EmbeddingProvider {
  EmbeddingEngineStatus get engineStatus;

  Future<void> initialize();

  Future<Int8List?> embed(Uint8List thumbnailBytes);

  Future<void> dispose();
}

/// On-device MobileNetV3-Small semantic embedder running via LiteRT / TFLite
/// `IsolateInterpreter` so inference never blocks the 120Hz UI thread.
///
/// Automatically inspects input/output tensor shapes and data types dynamically
/// at runtime and falls back cleanly to pure-Dart [ColorGridDescriptor] if native
/// TFLite cannot initialize on an unusual device or host test runner.
class TfliteEmbeddingProvider implements EmbeddingProvider {
  TfliteEmbeddingProvider({
    this.assetPath = 'assets/models/mobilenet_v3_small.tflite',
    this.threads = 2,
  });

  final String assetPath;
  final int threads;

  Interpreter? _interpreter;
  IsolateInterpreter? _isolateInterpreter;
  EmbeddingEngineStatus _status = EmbeddingEngineStatus.uninitialized;
  Future<void>? _initFuture;
  Future<void> _inferenceChain = Future<void>.value();
  bool _disposed = false;

  int _inputHeight = 224;
  int _inputWidth = 224;
  TensorType _inputType = TensorType.float32;
  int _outputDim = 1024;
  TensorType _outputType = TensorType.float32;

  @override
  EmbeddingEngineStatus get engineStatus => _status;

  @override
  Future<void> initialize() {
    if (_disposed) {
      return Future<void>.value();
    }
    if (_status != EmbeddingEngineStatus.uninitialized) {
      return Future<void>.value();
    }
    return _initFuture ??= _doInitialize();
  }

  Future<void> _doInitialize() async {
    Interpreter? interpreter;
    IsolateInterpreter? isolateInterpreter;
    try {
      final options = InterpreterOptions()..threads = threads;
      interpreter = await Interpreter.fromAsset(assetPath, options: options);

      final inputTensor = interpreter.getInputTensor(0);
      final inputShape = inputTensor.shape;
      if (inputShape.length >= 4) {
        _inputHeight = inputShape[1] > 0 ? inputShape[1] : 224;
        _inputWidth = inputShape[2] > 0 ? inputShape[2] : 224;
      }
      _inputType = inputTensor.type;

      final outputTensor = interpreter.getOutputTensor(0);
      final outputShape = outputTensor.shape;
      final totalOutput = outputShape.fold<int>(
        1,
        (prod, dim) => prod * (dim > 0 ? dim : 1),
      );
      _outputDim = totalOutput > 0 ? totalOutput : 1024;
      _outputType = outputTensor.type;

      isolateInterpreter = await IsolateInterpreter.create(
        address: interpreter.address,
        debugName: 'CullMobileNetV3Isolate',
      );

      if (_disposed) {
        await isolateInterpreter.close();
        interpreter.close();
        return;
      }

      _interpreter = interpreter;
      _isolateInterpreter = isolateInterpreter;
      _status = EmbeddingEngineStatus.tfliteMobileNetV3;
    } catch (_) {
      try {
        await isolateInterpreter?.close();
      } catch (_) {}
      try {
        interpreter?.close();
      } catch (_) {}
      _interpreter = null;
      _isolateInterpreter = null;
      _status = EmbeddingEngineStatus.liteFallback;
    }
  }

  @override
  Future<Int8List?> embed(Uint8List thumbnailBytes) async {
    if (_disposed || thumbnailBytes.isEmpty) {
      return null;
    }
    await initialize();
    if (_disposed) {
      return null;
    }

    final iso = _isolateInterpreter;
    if (_status != EmbeddingEngineStatus.tfliteMobileNetV3 || iso == null) {
      return Isolate.run<Int8List?>(
        () => ColorGridDescriptor.computeFromEncodedBytes(thumbnailBytes),
      );
    }

    // Serialize calls because IsolateInterpreter silently skips overlapping runs.
    final completer = Completer<Int8List?>();
    _inferenceChain = _inferenceChain.then((_) async {
      try {
        final vector = await _runSingleTflite(iso, thumbnailBytes);
        if (!completer.isCompleted) {
          completer.complete(vector);
        }
      } catch (_) {
        if (!completer.isCompleted) {
          final fallback = await Isolate.run<Int8List?>(
            () => ColorGridDescriptor.computeFromEncodedBytes(thumbnailBytes),
          );
          completer.complete(fallback);
        }
      }
    });
    return completer.future;
  }

  Future<Int8List?> _runSingleTflite(
    IsolateInterpreter iso,
    Uint8List thumbnailBytes,
  ) async {
    final targetW = _inputWidth;
    final targetH = _inputHeight;
    final inputType = _inputType;

    final preparedInput = await Isolate.run<Uint8List?>(
      () => _preprocessThumbnail(
        thumbnailBytes: thumbnailBytes,
        width: targetW,
        height: targetH,
        isFloat32: inputType == TensorType.float32,
        isInt8: inputType == TensorType.int8,
      ),
    );
    if (preparedInput == null || _disposed) {
      return null;
    }

    final outputDim = _outputDim;
    final outputType = _outputType;
    final Object outputTyped;
    final ByteBuffer outputBuffer;

    switch (outputType) {
      case TensorType.uint8:
        final list = Uint8List(outputDim);
        outputTyped = list;
        outputBuffer = list.buffer;
      case TensorType.int8:
        final list = Int8List(outputDim);
        outputTyped = list;
        outputBuffer = list.buffer;
      case TensorType.float32:
      default:
        final list = Float32List(outputDim);
        outputTyped = list;
        outputBuffer = list.buffer;
    }

    await iso.run(preparedInput, outputBuffer);

    final floatVec = Float32List(outputDim);
    if (outputTyped is Float32List) {
      floatVec.setAll(0, outputTyped);
    } else if (outputTyped is Uint8List) {
      for (var i = 0; i < outputDim; i++) {
        floatVec[i] = outputTyped[i].toDouble();
      }
    } else if (outputTyped is Int8List) {
      for (var i = 0; i < outputDim; i++) {
        floatVec[i] = outputTyped[i].toDouble();
      }
    }

    final unit = VectorMath.l2Normalize(floatVec);
    return VectorMath.quantizeToInt8(unit);
  }

  static Uint8List? _preprocessThumbnail({
    required Uint8List thumbnailBytes,
    required int width,
    required int height,
    required bool isFloat32,
    required bool isInt8,
  }) {
    final decoded = img.decodeImage(thumbnailBytes);
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      return null;
    }
    final resized = img.copyResize(decoded, width: width, height: height);
    final elementCount = width * height * 3;

    if (isFloat32) {
      final floats = Float32List(elementCount);
      var i = 0;
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final p = resized.getPixel(x, y);
          floats[i++] = p.rNormalized.toDouble();
          floats[i++] = p.gNormalized.toDouble();
          floats[i++] = p.bNormalized.toDouble();
        }
      }
      return floats.buffer.asUint8List();
    }

    if (isInt8) {
      final signed = Int8List(elementCount);
      var i = 0;
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final p = resized.getPixel(x, y);
          signed[i++] = ((p.rNormalized * 255.0).round() - 128).clamp(-128, 127);
          signed[i++] = ((p.gNormalized * 255.0).round() - 128).clamp(-128, 127);
          signed[i++] = ((p.bNormalized * 255.0).round() - 128).clamp(-128, 127);
        }
      }
      return signed.buffer.asUint8List();
    }

    final bytes = Uint8List(elementCount);
    var i = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final p = resized.getPixel(x, y);
        bytes[i++] = (p.rNormalized * 255.0).round().clamp(0, 255);
        bytes[i++] = (p.gNormalized * 255.0).round().clamp(0, 255);
        bytes[i++] = (p.bNormalized * 255.0).round().clamp(0, 255);
      }
    }
    return bytes;
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    final iso = _isolateInterpreter;
    _isolateInterpreter = null;
    final interpreter = _interpreter;
    _interpreter = null;
    if (iso != null) {
      try {
        await iso.close();
      } catch (_) {}
    }
    if (interpreter != null) {
      try {
        interpreter.close();
      } catch (_) {}
    }
  }
}
