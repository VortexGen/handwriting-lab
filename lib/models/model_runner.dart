import '../ink.dart';

enum OutputFormat { text, latex }

class ModelResult {
  const ModelResult(
    this.text,
    this.confidence,
    this.latencyMs, {
    this.source,
    this.format,
    this.tokenIds,
    this.timingsMs = const {},
  });
  final String? source;
  final OutputFormat? format;
  final List<int>? tokenIds;
  final Map<String, double> timingsMs;

  ModelResult fromRunner(ModelRunner runner) => ModelResult(
    text,
    confidence,
    latencyMs,
    source: runner.name,
    format: runner.format,
    tokenIds: tokenIds,
    timingsMs: timingsMs,
  );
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

class GenerationFailure extends FormatException {
  GenerationFailure(this.status, String message, Iterable<int> ids)
    : ids = List.unmodifiable(ids),
      super(message);
  final String status;
  final List<int> ids;
}

String recognitionStatus(Object error) => switch (error) {
  GenerationFailure() => error.status,
  ModelUnavailable() || UnimplementedError() => 'No disponible',
  FormatException() => 'Salida inválida',
  _ => 'Error',
};
