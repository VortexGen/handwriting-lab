import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'model_runner.dart';

const _ort = MethodChannel('flutter_onnxruntime');

class OnnxTensor {
  OnnxTensor(this.id, this.type, this.shape);
  final String id, type;
  final List<int> shape;

  static Future<OnnxTensor> create(
    TypedData data,
    String type,
    List<int> shape,
  ) async {
    final result = (await _ort.invokeMapMethod<String, Object?>(
      'createOrtValue',
      {'sourceType': type, 'data': data, 'shape': shape},
    ))!;
    return OnnxTensor(result['valueId'] as String, type, shape);
  }

  Future<List<num>> data() async {
    final output = (await _ort.invokeMapMethod<String, Object?>(
      'getOrtValueData',
      {'valueId': id},
    ))!;
    return (output['data'] as List).cast<num>();
  }

  Future<void> release() =>
      _ort.invokeMethod<void>('releaseOrtValue', {'valueId': id});
}

class OnnxSession {
  OnnxSession(this.id, this.inputs, this.outputs);
  final String id;
  final List<String> inputs, outputs;

  static Future<OnnxSession> open(String path) async {
    // The plugin protocol is pinned in pubspec so removing the optional plugin
    // leaves the rest of the app compilable.
    try {
      final result = (await _ort.invokeMapMethod<String, Object?>(
        'createSession',
        {
          'modelPath': path,
          'sessionOptions': {'intraOpNumThreads': 2},
        },
      ))!;
      return OnnxSession(
        result['sessionId'] as String,
        (result['inputNames'] as List).cast<String>(),
        (result['outputNames'] as List).cast<String>(),
      );
    } on MissingPluginException {
      throw const ModelUnavailable('Plugin ONNX ausente de esta compilación.');
    }
  }

  Future<Map<String, OnnxTensor>> run(Map<String, OnnxTensor> values) async {
    final result = (await _ort.invokeMapMethod<String, Object?>(
      'runInference',
      {
        'sessionId': id,
        'runOptions': <String, Object>{},
        'inputs': values.map(
          (name, value) => MapEntry(name, {'valueId': value.id}),
        ),
      },
    ))!;
    final tensors = <String, OnnxTensor>{};
    try {
      for (final entry in result.entries) {
        final value = entry.value as List;
        if (value.length != 3) {
          throw FormatException(
            'Salida ONNX no tensorial: ${entry.key}: $value',
          );
        }
        tensors[entry.key] = OnnxTensor(
          value[0] as String,
          value[1] as String,
          (value[2] as List).cast<int>(),
        );
      }
      return tensors;
    } catch (_) {
      await releaseTensors(tensors);
      rethrow;
    }
  }

  Future<void> close() =>
      _ort.invokeMethod<void>('closeSession', {'sessionId': id});
}

Future<void> releaseTensors(Map<String, OnnxTensor> tensors) =>
    Future.wait(tensors.values.map((tensor) => tensor.release()));
