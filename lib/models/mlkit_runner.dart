import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/services.dart';

import '../ink.dart';
import 'model_runner.dart';

class MlKitRunner extends ModelRunner {
  static const _channel = MethodChannel('google_mlkit_digital_ink_recognizer');
  MlKitRunner({
    this.writingArea,
    this.preContext,
    this.relativeTimestamps = false,
  });

  final Size? writingArea;
  final String? preContext;
  final bool relativeTimestamps;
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
    final origin = relativeTimestamps
        ? strokes.expand((stroke) => stroke).firstOrNull?.timestampMicros ?? 0
        : 0;
    final ink = {
      'strokes': [
        for (final stroke in strokes)
          {
            'points': [
              for (final point in stroke)
                {
                  'x': point.x,
                  'y': point.y,
                  't': (point.timestampMicros - origin) ~/ 1000,
                },
            ],
          },
      ],
    };
    final watch = Stopwatch()..start();
    final candidates =
        await _channel.invokeListMethod<Object>(
          'vision#startDigitalInkRecognizer',
          {
            'id': id,
            'ink': ink,
            'model': language,
            if (writingArea != null || preContext != null)
              'context': {
                if (preContext != null) 'preContext': preContext,
                if (writingArea case final area?)
                  'writingArea': {'width': area.width, 'height': area.height},
              },
          },
        ) ??
        const [];
    watch.stop();
    final elapsed = watch.elapsedMilliseconds;
    return candidates
        .cast<Map>()
        .map(
          (entry) => ModelResult(
            entry['text'] as String,
            (entry['score'] as num?)?.toDouble(),
            elapsed,
            timingsMs: {'clasificacion': watch.elapsedMicroseconds / 1000},
          ),
        )
        .toList();
  }

  @override
  Future<void> close() async {
    // The pinned Android plugin calls close() but never replies to CLOSE.
    // A timeout marks missing acknowledgement, not an observed release.
    final ids = _recognizers.values.toList();
    _recognizers.clear();
    await Future.wait(
      ids.map((id) async {
        try {
          await _channel
              .invokeMethod<void>('vision#closeDigitalInkRecognizer', {
                'id': id,
              })
              .timeout(const Duration(seconds: 1));
        } on TimeoutException {
          developer.log(
            'ML Kit no confirmó el cierre de $id.',
            name: 'HandwritingLab',
          );
        }
      }),
    );
  }
}
