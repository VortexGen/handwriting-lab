import '../ink.dart';
import 'model_runner.dart';
import 'onnx.dart';
import 'tokenizer.dart';

class PpRunner extends ModelRunner {
  PpRunner(this.requireFiles);
  final Future<({String weights, String tokenizer})> Function() requireFiles;
  PpImageProfile profile = PpImageProfile.paddle;
  OnnxSession? _session;
  ByteLevelTokenizer? _tokenizer;

  @override
  String get name => 'PP-FormulaNet-S v2';
  @override
  OutputFormat get format => OutputFormat.latex;

  @override
  Future<List<ModelResult>> recognize(
    List<Stroke> strokes, {
    String language = 'en-US',
  }) async {
    final timings = <String, double>{};
    if (_session == null) {
      final load = Stopwatch()..start();
      final files = await requireFiles();
      _tokenizer = await ByteLevelTokenizer.load(files.tokenizer);
      final session = await OnnxSession.open(files.weights);
      try {
        if (session.inputs.length != 1 || session.outputs.length != 1) {
          throw FormatException(
            'Firma PP incompatible: ${session.inputs} → ${session.outputs}.',
          );
        }
        await session.verifyInput(session.inputs.single, 'float32', [
          1,
          1,
          imageSide,
          imageSide,
        ]);
        _session = session;
        timings['carga'] = load.elapsedMicroseconds / 1000;
      } catch (_) {
        await session.close();
        rethrow;
      }
    }
    final session = _session!;
    final tokenizer = _tokenizer!;
    final watch = Stopwatch()..start();
    final pixels = await imageTensor(
      strokes,
      pp: true,
      timingsMs: timings,
      ppProfile: profile,
    );
    final input = await OnnxTensor.create(pixels, 'float32', [
      1,
      1,
      imageSide,
      imageSide,
    ]);
    try {
      final inference = Stopwatch()..start();
      final outputs = await session.run({session.inputs.single: input});
      timings['inferencia_onnx'] = inference.elapsedMicroseconds / 1000;
      try {
        final ids = outputs[session.outputs.single]!;
        if (!{'int32', 'int64'}.contains(ids.type) ||
            !(ids.shape.length == 1 ||
                (ids.shape.length == 2 && ids.shape.first == 1))) {
          throw FormatException(
            'Salida PP inválida: ${ids.type} ${ids.shape}.',
          );
        }
        final decoding = Stopwatch()..start();
        final tokens = List<int>.unmodifiable((await ids.data()).cast<int>());
        final decoded = tokenizer.decodeGeneration(
          tokens,
          eos: tokenizer.specialId('</s>'),
          leadingToken: tokenizer.specialId('<s>'),
          leadingTokenLimit: 3,
          pad: tokenizer.specialId('<pad>'),
        );
        timings['decodificacion'] = decoding.elapsedMicroseconds / 1000;
        return [
          ModelResult(
            decoded,
            null,
            watch.elapsedMilliseconds,
            tokenIds: tokens,
            timingsMs: Map.unmodifiable(timings),
          ),
        ];
      } finally {
        await releaseTensors(outputs);
      }
    } finally {
      await input.release();
    }
  }

  @override
  Future<void> close() async {
    final session = _session;
    _session = null;
    _tokenizer = null;
    await session?.close();
  }
}
