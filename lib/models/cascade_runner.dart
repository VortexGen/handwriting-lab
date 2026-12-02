import 'dart:math' as math;

import '../ink.dart';
import 'model_runner.dart';

bool validReading(String value) {
  if (value.trim().isEmpty ||
      !RegExp(
        r'^[\p{L}\p{M}\p{N}\s+*/=.,^_(){}\[\]\\|!%:;<>×÷−–√∑∫·±-]+$',
        unicode: true,
      ).hasMatch(value)) {
    return false;
  }
  const matching = {')': '(', ']': '[', '}': '{'};
  final stack = <String>[];
  for (final char in value.split('')) {
    if (matching.containsValue(char)) stack.add(char);
    if (matching.containsKey(char) &&
        (stack.isEmpty || stack.removeLast() != matching[char])) {
      return false;
    }
  }
  return stack.isEmpty;
}

({String? reason}) cascadeTrigger(String reading, List<Stroke> ink) {
  if (!validReading(reading)) return (reason: 'lectura inválida');
  final segments = [
    for (final stroke in ink)
      if (stroke.length >= 2)
        (first: stroke.first.offset, last: stroke.last.offset),
  ];
  final points = ink
      .expand((stroke) => stroke)
      .map((point) => point.offset)
      .toList();
  for (final segment in segments) {
    final delta = segment.last - segment.first;
    if (delta.dx.abs() < 12 || delta.dy.abs() > delta.dx.abs() * .18) continue;
    final left = math.min(segment.first.dx, segment.last.dx);
    final right = math.max(segment.first.dx, segment.last.dx);
    final y = (segment.first.dy + segment.last.dy) / 2;
    final nearby = points.where(
      (p) => p.dx >= left && p.dx <= right && (p.dy - y).abs() <= right - left,
    );
    if (nearby.any((p) => p.dy < y - 4) && nearby.any((p) => p.dy > y + 4)) {
      final vertical = segments.any(
        (other) =>
            (other.last.dy - other.first.dy).abs() >= 10 &&
            (other.last.dx - other.first.dx).abs() <
                (other.last.dy - other.first.dy).abs() * .25 &&
            other.first.dx > left &&
            other.first.dx < right &&
            (other.first.dy - y) * (other.last.dy - y) < 0,
      );
      if (vertical) {
        if (!reading.contains('+')) return (reason: 'cruz sin +');
      } else {
        return (reason: 'barra con tinta arriba y abajo');
      }
    }
  }

  for (final stroke in ink.where((stroke) => stroke.length >= 5)) {
    final first = stroke.first.offset;
    final end = stroke.last.offset;
    final bottom = stroke.reduce((a, b) => a.y > b.y ? a : b).offset;
    final top = stroke
        .skip(stroke.indexWhere((point) => point.offset == bottom))
        .reduce((a, b) => a.y < b.y ? a : b)
        .offset;
    if (bottom.dy > first.dy + 4 &&
        bottom.dx > first.dx &&
        top.dy < bottom.dy - 12 &&
        top.dx > bottom.dx &&
        end.dx > top.dx + 12 &&
        (end.dy - top.dy).abs() < 6) {
      return (reason: 'radical');
    }
  }
  return (reason: null);
}

class CascadeResult {
  const CascadeResult(
    this.runner,
    this.candidates,
    this.latencyMs,
    this.detail,
  );
  final ModelRunner runner;
  final List<ModelResult> candidates;
  final int latencyMs;
  final String? detail;
}

class CascadeRunner {
  CascadeRunner(this.ml, this.pp);
  final ModelRunner ml, pp;

  Future<CascadeResult> recognize(List<Stroke> ink, String language) async {
    List<ModelResult> initial = const [];
    Object? firstFailure;
    try {
      initial = await ml.recognize(ink, language: language);
    } catch (error) {
      firstFailure = error;
    }
    final firstMs = initial.firstOrNull?.latencyMs ?? 0;
    final reason = cascadeTrigger(initial.firstOrNull?.text ?? '', ink).reason;
    if (reason == null) return CascadeResult(ml, initial, firstMs, 'ML Kit');
    var ppMs = 0;
    try {
      final candidates = await pp.recognize(ink);
      ppMs = candidates.firstOrNull?.latencyMs ?? 0;
      if (candidates.isNotEmpty && validReading(candidates.first.text)) {
        return CascadeResult(
          pp,
          candidates,
          firstMs + ppMs,
          'PP activado: $reason${firstFailure == null ? '' : '. ML Kit: $firstFailure'}',
        );
      }
      throw const FormatException('PP devolvió una lectura inválida.');
    } catch (error) {
      if (firstFailure != null) {
        throw ModelUnavailable('ML Kit: $firstFailure. PP: $error');
      }
      return CascadeResult(
        ml,
        initial,
        firstMs + ppMs,
        'ML Kit conservado. PP ($reason): $error',
      );
    }
  }
}
