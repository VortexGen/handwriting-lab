import '../ink.dart';
import 'model_runner.dart';

class UniMerNetRunner extends ModelRunner {
  @override
  String get name => 'UniMERNet';
  @override
  OutputFormat get format => OutputFormat.latex;

  @override
  Future<List<ModelResult>> recognize(
    List<Stroke> strokes, {
    String language = 'en-US',
  }) async {
    throw UnimplementedError(
      'Faltan los pesos ONNX verificados, el tokenizer y '
      'la forma de entrada del checkpoint UniMERNet elegido.',
    );
  }
}
