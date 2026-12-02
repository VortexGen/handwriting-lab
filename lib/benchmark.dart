import 'package:flutter/services.dart';

import 'golden.dart';
import 'ink.dart';
import 'metrics.dart';
import 'models/cascade_runner.dart';
import 'models/mlkit_runner.dart';
import 'models/model_runner.dart';
import 'models/pp_runner.dart';
import 'models/trocr_runner.dart';
import 'workspace.dart';

enum Flow {
  english('A', 'ML Kit en-US'),
  spanish('B', 'ML Kit es-MX'),
  pp('C', 'PP-FormulaNet'),
  trocr('D', 'TrOCR'),
  cascade('E', 'Cascada'),
  all('F', 'Correr todos');

  const Flow(this.letter, this.label);
  final String letter, label;
}

typedef Trial = ({
  ModelRunner runner,
  String name,
  String language,
  bool cascade,
});

class Benchmark {
  final ml = MlKitRunner();
  final Map<String, ModelRunner> _runners = {
    'pp': PpRunner(() async {
      final paths = await ModelBundle.pp.paths();
      return (
        weights: paths['model.onnx']!,
        tokenizer: paths['tokenizer.json']!,
      );
    }),
    'trocr': TrocrRunner(() async {
      final paths = await ModelBundle.trocr.paths();
      return (
        encoder: paths['encoder_model.onnx']!,
        decoder: paths['decoder_model.onnx']!,
        tokenizer: paths['tokenizer.json']!,
      );
    }),
  };

  List<Trial> plan(Flow flow, String cascadeLanguage) {
    Trial single(
      ModelRunner runner, {
      String language = 'en-US',
      String? name,
    }) => (
      runner: runner,
      name: name ?? runner.name,
      language: language,
      cascade: false,
    );
    final english = single(ml, name: 'ML Kit en-US');
    final spanish = single(ml, language: 'es-MX', name: 'ML Kit es-MX');
    final pp = _runners['pp']!;
    final Trial cascade = (
      runner: pp,
      name: 'Cascada $cascadeLanguage',
      language: cascadeLanguage,
      cascade: true,
    );
    return switch (flow) {
      Flow.english => [english],
      Flow.spanish => [spanish],
      Flow.pp => [single(pp)],
      Flow.trocr => [single(_runners['trocr']!)],
      Flow.cascade => [cascade],
      Flow.all => [english, spanish, ..._runners.values.map(single), cascade],
    };
  }

  Future<void> releaseBundle(ModelBundle bundle) async {
    await _runners[bundle.name]?.close();
  }

  Future<void> finishTrial(Trial trial) async {
    if (trial.runner != ml) await trial.runner.close();
  }

  Future<void> close() async {
    await Future.wait([
      ml.close(),
      ..._runners.values.map((runner) => runner.close()),
    ]);
  }

  Future<EvaluationRow> run(
    Trial trial,
    List<Stroke> ink,
    GoldenCase? sample,
  ) async {
    final (:runner, name: model, :language, :cascade) = trial;
    if (ink.isEmpty) {
      return EvaluationRow(
        sample: sample,
        model: model,
        format: runner.format,
        status: 'Sin trazos',
      );
    }
    try {
      if (cascade) {
        final output = await CascadeRunner(ml, runner).recognize(ink, language);
        return EvaluationRow(
          sample: sample,
          model: model,
          format: output.runner.format,
          candidates: output.candidates,
          latencyMs: output.latencyMs,
          detail: output.detail,
        );
      }
      final watch = Stopwatch()..start();
      final candidates = await runner.recognize(ink, language: language);
      return EvaluationRow(
        sample: sample,
        model: model,
        format: runner.format,
        candidates: candidates,
        latencyMs:
            candidates.firstOrNull?.latencyMs ?? watch.elapsedMilliseconds,
      );
    } catch (error) {
      final detail = error is PlatformException
          ? '${error.code}: ${error.message ?? ''}'
          : error.toString();
      final status = error is ModelUnavailable || error is UnimplementedError
          ? 'No disponible'
          : 'Error';
      return EvaluationRow(
        sample: sample,
        model: model,
        format: runner.format,
        status: status,
        detail: detail,
      );
    }
  }
}
