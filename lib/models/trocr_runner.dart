import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../ink.dart';
import 'model_runner.dart';
import 'onnx.dart';
import 'tokenizer.dart';

class TrocrRunner extends ModelRunner {
  TrocrRunner(this.requireFiles);
  final Future<({String encoder, String decoder, String tokenizer})> Function()
  requireFiles;
  OnnxSession? _encoder, _decoder;
  ByteLevelTokenizer? _tokenizer;
  Map<String, dynamic>? _generation;

  @override
  String get name => 'TrOCR';
  @override
  OutputFormat get format => OutputFormat.latex;

  @override
  Future<List<ModelResult>> recognize(
    List<Stroke> strokes, {
    String language = 'en-US',
  }) async {
    final timings = <String, double>{};
    if (_encoder == null || _decoder == null) {
      final load = Stopwatch()..start();
      final paths = await requireFiles();
      _tokenizer = await ByteLevelTokenizer.load(paths.tokenizer);
      _generation =
          jsonDecode(
                await rootBundle.loadString(
                  'assets/trocr-generation-config.json',
                ),
              )
              as Map<String, dynamic>;
      final encoder = await OnnxSession.open(paths.encoder);
      try {
        _decoder = await OnnxSession.open(paths.decoder);
        _encoder = encoder;
        timings['carga'] = load.elapsedMicroseconds / 1000;
      } catch (_) {
        await encoder.close();
        rethrow;
      }
    }
    final encoder = _encoder!;
    final decoder = _decoder!;
    final tokenizer = _tokenizer!;
    if (encoder.inputs.length != 1 ||
        encoder.inputs.single != 'pixel_values' ||
        decoder.inputs.length != 2 ||
        !decoder.inputs.toSet().containsAll([
          'input_ids',
          'encoder_hidden_states',
        ])) {
      throw FormatException(
        'Firmas TrOCR incompatibles. Encoder: ${encoder.inputs}. Decoder: ${decoder.inputs}.',
      );
    }

    final watch = Stopwatch()..start();
    final pixels = await imageTensor(strokes, pp: false, timingsMs: timings);
    final input = await OnnxTensor.create(pixels, 'float32', [
      1,
      3,
      imageSide,
      imageSide,
    ]);
    try {
      final encoderWatch = Stopwatch()..start();
      final features = await encoder.run({'pixel_values': input});
      timings['encoder'] = encoderWatch.elapsedMicroseconds / 1000;
      try {
        final hidden = features['last_hidden_state'];
        if (hidden == null ||
            hidden.type != 'float32' ||
            hidden.shape.join(',') != '1,577,768') {
          throw const FormatException(
            'Se esperaba last_hidden_state float32 [1,577,768].',
          );
        }
        final generation = _generation!;
        final start = generation['decoder_start_token_id'] as int;
        final eos = generation['eos_token_id'] as int;
        final ids = <int>[start];
        final decoderWatch = Stopwatch()..start();
        for (var step = 0; step < 128; step++) {
          final next = await _nextToken(decoder, hidden, ids);
          ids.add(next);
          if (next == eos) {
            timings['decoder'] = decoderWatch.elapsedMicroseconds / 1000;
            final textWatch = Stopwatch()..start();
            final text = tokenizer.decodeGeneration(
              ids,
              eos: eos,
              leadingToken: start,
              generatedBos: generation['bos_token_id'] as int?,
            );
            timings['decodificacion'] = textWatch.elapsedMicroseconds / 1000;
            return [
              ModelResult(
                text,
                null,
                watch.elapsedMilliseconds,
                tokenIds: List.unmodifiable(ids),
                timingsMs: Map.unmodifiable(timings),
              ),
            ];
          }
        }
        throw GenerationFailure(
          'Secuencia incompleta',
          'TrOCR alcanzó 128 pasos sin EOS.',
          ids,
        );
      } finally {
        await releaseTensors(features);
      }
    } finally {
      await input.release();
    }
  }

  Future<int> _nextToken(
    OnnxSession session,
    OnnxTensor hidden,
    List<int> ids,
  ) async {
    final input = await OnnxTensor.create(Int64List.fromList(ids), 'int64', [
      1,
      ids.length,
    ]);
    try {
      final outputs = await session.run({
        'encoder_hidden_states': hidden,
        'input_ids': input,
      });
      try {
        final logits = outputs['logits'];
        if (logits == null ||
            logits.shape.length != 3 ||
            logits.type != 'float32' ||
            logits.shape.first != 1 ||
            logits.shape[1] != ids.length ||
            logits.shape.last != 50265) {
          throw const FormatException(
            'El decoder TrOCR debe devolver logits [1, secuencia, vocabulario].',
          );
        }
        final values = await logits.data();
        if (values.length != ids.length * logits.shape.last) {
          throw const FormatException('Longitud de logits inconsistente.');
        }
        final start = values.length - logits.shape.last;
        var best = start;
        if (!values[start].isFinite) {
          throw const FormatException('El decoder devolvió logits no finitos.');
        }
        for (var i = start + 1; i < values.length; i++) {
          if (!values[i].isFinite) {
            throw const FormatException(
              'El decoder devolvió logits no finitos.',
            );
          }
          if (values[i] > values[best]) best = i;
        }
        return best - start;
      } finally {
        await releaseTensors(outputs);
      }
    } finally {
      await input.release();
    }
  }

  @override
  Future<void> close() async {
    final encoder = _encoder;
    final decoder = _decoder;
    _encoder = null;
    _decoder = null;
    _tokenizer = null;
    _generation = null;
    try {
      await decoder?.close();
    } finally {
      await encoder?.close();
    }
  }
}
