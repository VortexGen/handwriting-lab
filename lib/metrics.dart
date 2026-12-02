import 'golden.dart';
import 'models/model_runner.dart';

String normalizeSpaces(String value) =>
    value.trim().replaceAll(RegExp(r'\s+', unicode: true), ' ');

double characterErrorRate(String actual, String expected) {
  final target = normalizeSpaces(expected).runes.toList();
  final source = normalizeSpaces(actual).runes;
  if (target.isEmpty) {
    throw ArgumentError('CER requiere una referencia no vacía.');
  }
  var previous = List<int>.generate(target.length + 1, (i) => i);
  var row = 0;
  for (final char in source) {
    final current = List<int>.filled(target.length + 1, 0)..[0] = ++row;
    for (var i = 1; i <= target.length; i++) {
      final deletion = previous[i] + 1;
      final insertion = current[i - 1] + 1;
      final replace = previous[i - 1] + (char == target[i - 1] ? 0 : 1);
      current[i] = [
        deletion,
        insertion,
        replace,
      ].reduce((a, b) => a < b ? a : b);
    }
    previous = current;
  }
  return previous.last / target.length;
}

class EvaluationRow {
  const EvaluationRow({
    required this.sample,
    required this.model,
    required this.format,
    this.candidates = const [],
    this.status = 'OK',
    this.latencyMs,
    this.detail,
  });
  final GoldenCase? sample;
  final String model, status;
  final OutputFormat format;
  final List<ModelResult> candidates;
  final int? latencyMs;
  final String? detail;

  String? get reference => sample?.reference(format);
  bool get scored => status == 'OK' && reference != null;
  String? get top1 => candidates.isEmpty ? null : candidates.first.text;
  bool? get exact => scored
      ? normalizeSpaces(top1 ?? '') == normalizeSpaces(reference!)
      : null;
  bool? get top5 => scored
      ? candidates
            .take(5)
            .any(
              (result) =>
                  normalizeSpaces(result.text) == normalizeSpaces(reference!),
            )
      : null;
  double? get cer => scored ? characterErrorRate(top1 ?? '', reference!) : null;
}

double? expRate(Iterable<EvaluationRow> rows) {
  final scored = rows.where((row) => row.scored).toList();
  if (scored.isEmpty) return null;
  return 100 * scored.where((row) => row.exact == true).length / scored.length;
}

String resultsCsv(Iterable<EvaluationRow> rows) {
  String escape(Object? value) {
    final raw = value?.toString() ?? '';
    return raw.contains(RegExp(r'[,"\r\n]'))
        ? '"${raw.replaceAll('"', '""')}"'
        : raw;
  }

  return [
    'id,modelo,top1,top5_contiene_verdad,CER,latencia_ms,acierta_exactamente,estado,referencia',
    for (final row in rows)
      [
        row.sample?.id,
        row.model,
        row.top1,
        row.top5,
        row.cer,
        row.latencyMs,
        row.exact,
        row.detail == null ? row.status : '${row.status}: ${row.detail}',
        row.reference,
      ].map(escape).join(','),
    '',
  ].join('\r\n');
}
