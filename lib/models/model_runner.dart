import '../ink.dart';

enum OutputFormat { text, latex }

class ModelResult {
  const ModelResult(this.text, this.confidence, this.latencyMs);
  final String text;
  final double? confidence;
  final int latencyMs;
}

class ModelUnavailable implements Exception {
  const ModelUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class ModelRunner {
  String get name;
  OutputFormat get format;
  Future<List<ModelResult>> recognize(
    List<Stroke> strokes, {
    String language = 'en-US',
  });
  Future<void> close() async {}
}
