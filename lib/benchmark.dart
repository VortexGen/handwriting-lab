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
  cascade('E', 'ML Kit → PP'),
  all('F', 'Comparar estrategias'),
  cascadeTrocr('G', 'ML Kit → TrOCR'),
  cascadeBoth('H', 'ML Kit → PP → TrOCR'),
  manual('I', 'Todos · revisión manual');

  bool get usesCascade => switch (this) {
    Flow.cascade ||
    Flow.cascadeTrocr ||
    Flow.cascadeBoth ||
    Flow.manual => true,
    _ => false,
  };

  const Flow(this.letter, this.label);
  final String letter, label;
}

typedef Trial = ({
  ModelRunner runner,
  String name,
  String language,
  List<ModelRunner> alternatives,
  bool manual,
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

  PpImageProfile get ppProfile => (_runners['pp']! as PpRunner).profile;
  set ppProfile(PpImageProfile value) =>
      (_runners['pp']! as PpRunner).profile = value;

  List<Trial> plan(Flow flow, String cascadeLanguage) {
    Trial single(
      ModelRunner runner, {
      String language = 'en-US',
      String? name,
    }) => (
      runner: runner,
      name: name ?? runner.name,
      language: language,
      alternatives: const [],
      manual: false,
    );
    final english = single(ml, name: 'ML Kit en-US');
    final spanish = single(ml, language: 'es-MX', name: 'ML Kit es-MX');
    final pp = _runners['pp']!;
    final trocr = _runners['trocr']!;
    Trial cascade(Flow strategy, List<ModelRunner> alternatives) => (
      runner: ml,
      name: '${strategy.label} $cascadeLanguage',
      language: cascadeLanguage,
      alternatives: alternatives,
      manual: strategy == Flow.manual,
    );
    return switch (flow) {
      Flow.english => [english],
      Flow.spanish => [spanish],
      Flow.pp => [single(pp)],
      Flow.trocr => [single(trocr)],
      Flow.cascade => [
        cascade(flow, [pp]),
      ],
      Flow.cascadeTrocr => [
        cascade(flow, [trocr]),
      ],
      Flow.cascadeBoth || Flow.manual => [
        cascade(flow, [pp, trocr]),
      ],
      Flow.all => [
        for (final strategy in Flow.values)
          if (strategy != Flow.all) ...plan(strategy, cascadeLanguage),
      ],
    };
  }

  Future<void> releaseBundle(ModelBundle bundle) async {
    await _runners[bundle.name]?.close();
  }

  Future<void> finishTrial(Trial trial) async {
    for (final runner in [trial.runner, ...trial.alternatives]) {
      if (runner != ml) await runner.close();
    }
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
    final (:runner, name: model, :language, :alternatives, :manual) = trial;
    if (ink.isEmpty) {
      return EvaluationRow(
        sample: sample,
        model: model,
        format: runner.format,
        status: 'Sin trazos',
        profile:
            runner is PpRunner || alternatives.any((model) => model is PpRunner)
            ? ppProfile.name
            : 'original',
      );
    }
    final watch = Stopwatch()..start();
    try {
      if (alternatives.isNotEmpty) {
        final output = await CascadeRunner(
          ml,
          alternatives,
          manual: manual,
        ).recognize(ink, language);
        return EvaluationRow(
          sample: sample,
          model: model,
          format: runner.format,
          candidates: output.candidates,
          latencyMs: output.latencyMs,
          status: output.candidates.isEmpty ? 'Error' : 'OK',
          cascadeReason: output.reason,
          profile: alternatives.any((model) => model is PpRunner)
              ? ppProfile.name
              : 'original',
          stages: output.stages,
          detail: [
            if (output.reason != null) output.reason!,
            for (final stage in output.stages)
              if (stage.error != null) '${stage.model}: ${stage.error}',
          ].join('\n'),
        );
      }
      final candidates = await runner.recognize(ink, language: language);
      if (candidates.isEmpty || candidates.first.text.trim().isEmpty) {
        throw const FormatException('El modelo no produjo una lectura.');
      }
      return EvaluationRow(
        sample: sample,
        model: model,
        format: runner.format,
        profile: runner is PpRunner ? ppProfile.name : 'original',
        candidates: candidates
            .map((candidate) => candidate.fromRunner(runner))
            .toList(),
        latencyMs: watch.elapsedMilliseconds,
      );
    } catch (error, stack) {
      return EvaluationRow(
        sample: sample,
        model: model,
        format: runner.format,
        status: recognitionStatus(error),
        profile: runner is PpRunner ? ppProfile.name : 'original',
        detail: '$error\n$stack',
        latencyMs: watch.elapsedMilliseconds,
        tokenIds: error is GenerationFailure ? error.ids : null,
      );
    }
  }
}
