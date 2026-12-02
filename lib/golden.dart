import 'dart:convert';
import 'ink.dart';
import 'models/model_runner.dart';

class GoldenCase {
  GoldenCase(
    this.id,
    this.category,
    this.write,
    this.latex,
    this.text,
    this.confusion,
    this.expected,
    this.strokes, {
    this.textFragment,
  });

  factory GoldenCase.fromJson(Map<String, dynamic> map) => GoldenCase(
    map['id'] as String,
    map['category'] as String,
    map['write'] as String,
    map['ground_truth_latex'] as String,
    map['ground_truth_text'] as String,
    map['confusion'] as String,
    map['expected'] as String? ?? 'math',
    map.containsKey('strokes') ? readStrokes(map['strokes']) : const [],
    textFragment: map['ground_truth_text_fragment'] as String?,
  );

  final String id, category, write, latex, text, confusion, expected;
  final List<Stroke> strokes;
  final String? textFragment;

  String? reference(OutputFormat format) {
    // Mixed references score the complete line for every output format.
    if (expected == 'mixed') return text.isEmpty ? null : text;
    if (format == OutputFormat.latex) return latex.isEmpty ? null : latex;
    return text.isEmpty ? null : text;
  }

  Map<String, Object> toJson(List<Stroke> ink) => {
    'id': id,
    'category': category,
    'write': write,
    'ground_truth_latex': latex,
    'ground_truth_text': text,
    'ground_truth_text_fragment': ?textFragment,
    'confusion': confusion,
    'expected': expected,
    'strokes': encodeStrokes(ink),
  };
}

List<GoldenCase> readGolden(String json) {
  final map = jsonDecode(json) as Map<String, dynamic>;
  final cases = (map['cases'] as List)
      .map(
        (entry) => GoldenCase.fromJson(Map<String, dynamic>.from(entry as Map)),
      )
      .toList();
  if (cases.map((entry) => entry.id).toSet().length != cases.length) {
    throw const FormatException('Hay casos con id duplicado.');
  }
  return cases;
}
