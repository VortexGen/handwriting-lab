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

typedef CascadeStage = ({
  String model,
  int latencyMs,
  String? error,
  String? status,
  List<int>? tokenIds,
});

class CascadeResult {
  const CascadeResult(
    this.candidates,
    this.latencyMs,
    this.reason,
    this.stages,
  );
  final List<ModelResult> candidates;
  final int latencyMs;
  final String? reason;
  final List<CascadeStage> stages;
}

class CascadeRunner {
  CascadeRunner(this.ml, this.alternatives, {this.manual = false});
  final ModelRunner ml;
  final List<ModelRunner> alternatives;
  final bool manual;

  Future<CascadeResult> recognize(List<Stroke> ink, String language) async {
    final watch = Stopwatch()..start();
    final candidates = <ModelResult>[];
    final stages = <CascadeStage>[];

    Future<void> run(ModelRunner runner) async {
      final stage = Stopwatch()..start();
      String? diagnostic, status;
      List<int>? tokenIds;
      try {
        final readings = await runner.recognize(ink, language: language);
        if (readings.isEmpty || readings.first.text.trim().isEmpty) {
          throw const FormatException('El modelo no produjo una lectura.');
        }
        candidates.addAll(
          readings.map((reading) => reading.fromRunner(runner)),
        );
      } catch (error, stack) {
        diagnostic = '$error\n$stack';
        status = recognitionStatus(error);
        if (error is GenerationFailure) tokenIds = error.ids;
      } finally {
        stages.add((
          model: runner.name,
          latencyMs: stage.elapsedMilliseconds,
          error: diagnostic,
          status: status,
          tokenIds: tokenIds,
        ));
      }
    }

    await run(ml);
    final reason = manual
        ? 'revisión manual'
        : cascadeTrigger(candidates.firstOrNull?.text ?? '', ink).reason ??
              (candidates.map((candidate) => candidate.text).toSet().length > 1
                  ? 'ML Kit produjo interpretaciones distintas'
                  : null);
    if (reason != null) {
      for (final runner in alternatives) {
        await run(runner);
      }
    }
    return CascadeResult(candidates, watch.elapsedMilliseconds, reason, stages);
  }
}
