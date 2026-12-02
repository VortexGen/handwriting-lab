import 'dart:async';

import 'package:flutter/services.dart';

import '../ink.dart';
import 'model_runner.dart';

class MlKitRunner extends ModelRunner {
  static const _channel = MethodChannel('google_mlkit_digital_ink_recognizer');
  static var _nextId = 0;
  final _recognizers = <String, String>{};

  @override
  String get name => 'ML Kit';
  @override
  OutputFormat get format => OutputFormat.text;

  Future<bool> isInstalled(String language) => _manage(language, 'check');
  Future<bool> download(String language) => _manage(language, 'download');

  Future<bool> _manage(String language, String task) async {
    try {
      final result = await _channel.invokeMethod<Object>(
        'vision#manageInkModels',
        {'model': language, 'task': task, 'wifi': false},
      );
      return task == 'check' ? result == true : result == 'success';
    } on MissingPluginException {
      throw const ModelUnavailable(
        'Plugin ML Kit ausente de esta compilación.',
      );
    }
  }

  @override
  Future<List<ModelResult>> recognize(
    List<Stroke> strokes, {
    String language = 'en-US',
  }) async {
    if (!await isInstalled(language)) {
      throw ModelUnavailable(
        'Modelo $language no instalado. Descárgalo en Modelos.',
      );
    }
    final id = _recognizers.putIfAbsent(language, () => 'lab-${++_nextId}');
    final ink = {
      'strokes': [
        for (final stroke in strokes)
          {
            'points': [
              for (final point in stroke)
                {
                  'x': point.x,
                  'y': point.y,
                  't': point.timestampMicros ~/ 1000,
                },
            ],
          },
      ],
    };
    final watch = Stopwatch()..start();
    final candidates =
        await _channel.invokeListMethod<Object>(
          'vision#startDigitalInkRecognizer',
          {'id': id, 'ink': ink, 'model': language},
        ) ??
        const [];
    final elapsed = watch.elapsedMilliseconds;
    final seen = <String>{};
    return candidates
        .cast<Map>()
        .where((entry) => seen.add(entry['text'] as String))
        .take(8)
        .map(
          (entry) => ModelResult(
            entry['text'] as String,
            (entry['score'] as num?)?.toDouble(),
            elapsed,
          ),
        )
        .toList();
  }

  @override
  Future<void> close() async {
    // Android's pinned plugin handles close without sending a channel reply.
    for (final id in _recognizers.values) {
      unawaited(
        _channel
            .invokeMethod<void>('vision#closeDigitalInkRecognizer', {'id': id})
            .timeout(const Duration(seconds: 1), onTimeout: () {}),
      );
    }
    _recognizers.clear();
  }
}
