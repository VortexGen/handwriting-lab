import '../ink.dart';
import 'model_runner.dart';
import 'onnx.dart';
import 'tokenizer.dart';

class PpRunner extends ModelRunner {
  PpRunner(this.requireFiles);
  final Future<({String weights, String tokenizer})> Function() requireFiles;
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
    final files = await requireFiles();
    final tokenizer = _tokenizer ??= await ByteLevelTokenizer.load(
      files.tokenizer,
    );
    final session = _session ??= await OnnxSession.open(files.weights);
    if (session.inputs.length != 1 || session.outputs.length != 1) {
      throw FormatException(
        'Se esperaba un tensor de imagen y una salida de ids. '
        'Entradas: ${session.inputs}. Salidas: ${session.outputs}.',
      );
    }

    final watch = Stopwatch()..start();
    final pixels = await imageTensor(strokes, pp: true);
    final input = await OnnxTensor.create(pixels, 'float32', [
      1,
      1,
      imageSide,
      imageSide,
    ]);
    try {
      final outputs = await session.run({session.inputs.single: input});
      try {
        final ids = outputs[session.outputs.single]!;
        if (!{'int32', 'int64'}.contains(ids.type) ||
            !(ids.shape.length == 1 ||
                (ids.shape.length == 2 && ids.shape.first == 1))) {
          throw FormatException(
            'Salida PP inválida: ${ids.type} ${ids.shape}.',
          );
        }
        final decoded = tokenizer.decode((await ids.data()).cast<int>());
        return [ModelResult(decoded, null, watch.elapsedMilliseconds)];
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
