import 'dart:convert';
import 'dart:io';

import 'math_structure.dart';
import 'models/cascade_runner.dart';
import 'golden.dart';
import 'models/model_runner.dart';
import 'workspace.dart';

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
    this.profile = 'original',
    this.latencyMs,
    this.detail,
    this.tokenIds,
    this.cascadeReason,
    this.stages = const [],
  });
  final GoldenCase? sample;
  final String model, status, profile;
  final OutputFormat format;
  final List<ModelResult> candidates;
  final int? latencyMs;
  final String? detail, cascadeReason;
  final List<int>? tokenIds;
  final List<CascadeStage> stages;

  String? get reference => sample?.reference(format);
  bool get applicable => reference != null;
  bool get processed => status != 'Sin trazos';
  bool get successful => status == 'OK' && candidates.isNotEmpty;
  bool get scored => applicable && successful;
  String? get top1 => candidates.firstOrNull?.text;

  String? _literalReference(ModelResult result) =>
      sample?.reference(result.format ?? format);

  bool _literalMatch(ModelResult result) {
    final expected = _literalReference(result);
    return expected != null &&
        normalizeSpaces(result.text) == normalizeSpaces(expected);
  }

  bool _structuralMatch(ModelResult result) {
    final expected = sample!;
    if (expected.expected != 'math') {
      return normalizeSpaces(result.text) == normalizeSpaces(expected.text);
    }
    final reading = normalizeSpaces(result.text);
    if ([expected.latex, expected.text].any(
      (reference) =>
          reference.isNotEmpty && reading == normalizeSpaces(reference),
    )) {
      return true;
    }
    final canonical = mathStructure(expected.latex);
    final observed = mathStructure(result.text);
    return canonical != null &&
        observed != null &&
        jsonEncode(canonical) == jsonEncode(observed);
  }

  bool? _match(int limit, {bool structural = false}) => scored
      ? candidates
            .take(limit)
            .any(structural ? _structuralMatch : _literalMatch)
      : null;

  bool? get exact => _match(1);
  bool? get top3 => _match(3);
  bool? get top5 => _match(5);
  bool? get anyExact => _match(candidates.length);
  bool? get structural => _match(1, structural: true);
  bool? get structuralTop3 => _match(3, structural: true);
  bool? get structuralTop5 => _match(5, structural: true);
  bool? get anyStructural => _match(candidates.length, structural: true);

  double? get cer {
    if (!scored) return null;
    final expected = _literalReference(candidates.first);
    return expected == null ? null : characterErrorRate(top1!, expected);
  }

  bool? get mixedTextTop1 {
    final fragment = sample?.textFragment;
    if (!successful || fragment == null) return null;
    final reading = normalizeSpaces(top1!);
    return reading == fragment || reading.startsWith('$fragment ');
  }

  bool? get mixedMathTop1 {
    if (!successful || sample?.expected != 'mixed') return null;
    final reading = normalizeSpaces(top1!);
    final prefix = '${sample!.textFragment} ';
    final math = reading.startsWith(prefix)
        ? reading.substring(prefix.length)
        : reading;
    final expected = mathStructure(sample!.latex);
    return expected != null &&
        jsonEncode(mathStructure(math)) == jsonEncode(expected);
  }

  Map<String, Object?> _modelMetadata(String source) => switch (source) {
    'TrOCR' => {
      'checkpoint':
          'onnx-community/latex_finetuned-ONNX@${ModelBundle.trocrRevision}',
      'sha256': ModelBundle.trocrHashes,
      'backend': 'CPU',
      'runtime_android_fijado': '1.32.0',
    },
    'PP-FormulaNet-S v2' => {
      'checkpoint':
          'PaddlePaddle/PP-FormulaNet-S@0572450e501be9eb1b1cdb7e00fccf4b22fab4df',
      'exportacion':
          'VortexGen/ink-formula-lab@6c53480f17aab89e75e63d9116ed49b06c635d61',
      'sha256': ModelBundle.ppHashes,
      'backend': 'CPU',
      'runtime_android_fijado': '1.32.0',
    },
    _ => const {},
  };

  Map<String, Object?> toJson() => {
    'id': sample?.id,
    'categoria': sample?.category,
    'modelo': model,
    'manifiesto_esperado': _modelMetadata(model),
    'perfil': profile,
    'sistema': Platform.operatingSystemVersion,
    'version_app': '1.0.0+1',
    'commit': const String.fromEnvironment(
      'LAB_COMMIT',
      defaultValue: 'sin registrar',
    ),
    'referencia_texto': sample?.text,
    'referencia_latex': sample?.latex,
    'alcance_latex': sample?.expected == 'mixed'
        ? 'fragmento matemático'
        : 'completo',
    'aplicable': applicable,
    'procesado': processed,
    'exitoso': successful,
    'estado': status,
    'detalle': detail,
    'motivo_cascada': cascadeReason,
    'latencia_total_ms': latencyMs,
    'tokens_fallidos': tokenIds,
    'top1': top1,
    'exacto_top1': exact,
    'exacto_top3': top3,
    'exacto_top5': top5,
    'exacto_disponible': anyExact,
    'estructural_top1': structural,
    'estructural_top3': structuralTop3,
    'estructural_top5': structuralTop5,
    'estructural_disponible': anyStructural,
    'CER': cer,
    'mixto_texto_top1': mixedTextTop1,
    'mixto_matematica_top1': mixedMathTop1,
    'candidatos': [
      for (final candidate in candidates)
        {
          ..._modelMetadata(candidate.source ?? model),
          'texto': candidate.text,
          'modelo': candidate.source ?? model,
          'formato': (candidate.format ?? format).name,
          'perfil': candidate.source == 'PP-FormulaNet-S v2'
              ? profile
              : 'original',
          'puntuacion_motor': candidate.confidence,
          'latencia_ms': candidate.latencyMs,
          'fases_ms': candidate.timingsMs,
          'tokens': candidate.tokenIds,
        },
    ],
    'etapas': [
      for (final stage in stages)
        {
          ..._modelMetadata(stage.model),
          'modelo': stage.model,
          'latencia_ms': stage.latencyMs,
          'error': stage.error,
          'estado_fallo': stage.status,
          'tokens': stage.tokenIds,
        },
    ],
  };
}

double? expRate(Iterable<EvaluationRow> rows) {
  final scored = rows.where((row) => row.scored).toList();
  if (scored.isEmpty) return null;
  return 100 * scored.where((row) => row.exact == true).length / scored.length;
}

Map<String, Object?> coverage(Iterable<EvaluationRow> rows) {
  final applicable = rows.where((row) => row.applicable).toList();
  final processed = applicable.where((row) => row.processed).toList();
  final successful = processed.where((row) => row.successful).length;
  final exact = processed.where((row) => row.exact == true).length;
  final structural = processed.where((row) => row.structural == true).length;
  return {
    'aplicables': applicable.length,
    'no_aplicables': rows.length - applicable.length,
    'procesados': processed.length,
    'exitosos': successful,
    'fallidos': processed.length - successful,
    'incompletos': processed
        .where((row) => row.status == 'Secuencia incompleta')
        .length,
    'invalidos': processed
        .where((row) => row.status == 'Salida inválida')
        .length,
    'sin_trazos': applicable.length - processed.length,
    'exactos': exact,
    'estructurales': structural,
    'exactitud_entre_exitosos': successful == 0 ? null : exact / successful,
    'exactitud_sobre_aplicables': applicable.isEmpty
        ? null
        : exact / applicable.length,
    'estructura_sobre_aplicables': applicable.isEmpty
        ? null
        : structural / applicable.length,
  };
}

String resultsJson(Iterable<EvaluationRow> rows) =>
    const JsonEncoder.withIndent('  ').convert({
      'schema': 2,
      'resultados': rows.map((row) => row.toJson()).toList(),
      'cobertura': [
        for (final model in rows.map((row) => row.model).toSet())
          for (final category
              in rows
                  .where((row) => row.model == model)
                  .map((row) => row.sample?.category)
                  .toSet())
            {
              'modelo': model,
              'categoria': category,
              ...coverage(
                rows.where(
                  (row) =>
                      row.model == model && row.sample?.category == category,
                ),
              ),
            },
      ],
    });

String resultsCsv(Iterable<EvaluationRow> rows) {
  String escape(Object? value) {
    final raw = switch (value) {
      List() || Map() => jsonEncode(value),
      _ => value?.toString() ?? '',
    };
    return raw.contains(RegExp(r'[,"\r\n]'))
        ? '"${raw.replaceAll('"', '""')}"'
        : raw;
  }

  final records = rows.map((row) => row.toJson()).toList();
  final fields = records.firstOrNull?.keys ?? const <String>[];
  return [
    fields.join(','),
    for (final record in records)
      fields.map((field) => escape(record[field])).join(','),
    '',
  ].join('\r\n');
}
