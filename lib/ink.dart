import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'pp_image.dart';

class InkPoint {
  const InkPoint(
    this.x,
    this.y,
    this.pressure,
    this.timestampMicros,
    this.deviceKind,
  );

  factory InkPoint.fromJson(Object? value) {
    if (value
        case {
          'x': num x,
          'y': num y,
          'pressure': num pressure,
          'timestampMicros': int time,
          'deviceKind': String kind,
        }
        when x.isFinite &&
            y.isFinite &&
            pressure.isFinite &&
            time >= 0 &&
            kind.isNotEmpty) {
      return InkPoint(
        x.toDouble(),
        y.toDouble(),
        pressure.toDouble(),
        time,
        kind,
      );
    }
    throw const FormatException(
      'Punto inválido: revisa x, y, pressure, timestampMicros y deviceKind.',
    );
  }

  final double x;
  final double y;
  final double pressure;
  final int timestampMicros;
  final String deviceKind;

  ui.Offset get offset => ui.Offset(x, y);
  double get width => 1 + 3 * pressure.clamp(0.0, 1.0);

  Map<String, Object> toJson() => {
    'x': x,
    'y': y,
    'pressure': pressure,
    'timestampMicros': timestampMicros,
    'deviceKind': deviceKind,
  };
}

typedef Stroke = List<InkPoint>;

List<Stroke> readStrokes(Object? value) {
  if (value is! List) throw const FormatException('Falta la lista strokes.');
  return List.unmodifiable(
    value.map((stroke) {
      final points = stroke is Map ? stroke['points'] : stroke;
      if (points is! List || points.isEmpty) {
        throw const FormatException('Cada trazo debe tener al menos un punto.');
      }
      return List<InkPoint>.unmodifiable(points.map(InkPoint.fromJson));
    }),
  );
}

List<Object> encodeStrokes(List<Stroke> strokes) => [
  for (final stroke in strokes) [for (final point in stroke) point.toJson()],
];

void paintInk(ui.Canvas canvas, List<Stroke> strokes, ui.Color color) {
  final paint = ui.Paint()
    ..color = color
    ..strokeCap = ui.StrokeCap.round;
  for (final stroke in strokes) {
    if (stroke.isEmpty) continue;
    final first = stroke.first;
    canvas.drawCircle(first.offset, first.width / 2, paint);
    for (var i = 1; i < stroke.length; i++) {
      final previous = stroke[i - 1];
      final point = stroke[i];
      paint.strokeWidth = (previous.width + point.width) / 2;
      canvas.drawLine(previous.offset, point.offset, paint);
    }
  }
}

const imageSide = 384;

enum PpImageProfile {
  paddle('PaddleX'),
  original('Original');

  const PpImageProfile(this.label);
  final String label;
}

Future<ui.Image> renderInk(List<Stroke> strokes) async {
  ui.Rect? bounds;
  for (final point in strokes.expand((stroke) => stroke)) {
    final area = ui.Rect.fromCircle(
      center: point.offset,
      radius: point.width / 2,
    );
    bounds = bounds?.expandToInclude(area) ?? area;
  }
  if (bounds == null) {
    throw const FormatException('Escribe o importa trazos primero.');
  }

  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src);
  final scale = imageSide / math.max(bounds.width, bounds.height);
  canvas.translate(imageSide / 2, imageSide / 2);
  canvas.scale(scale);
  canvas.translate(-bounds.center.dx, -bounds.center.dy);
  paintInk(canvas, strokes, const ui.Color(0xFF000000));
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(imageSide, imageSide);
  } finally {
    picture.dispose();
  }
}

double normalizePpPixel(int pixel) => (pixel / 255 - 0.7931) / 0.1738;

Future<Float32List> imageTensor(
  List<Stroke> strokes, {
  required bool pp,
  Map<String, double>? timingsMs,
  PpImageProfile ppProfile = PpImageProfile.original,
}) async {
  final watch = Stopwatch()..start();
  final image = await renderInk(strokes);
  timingsMs?['rasterizacion'] = watch.elapsedMicroseconds / 1000;
  watch.reset();
  try {
    final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    const pixels = imageSide * imageSide;
    final values = Float32List(pixels * (pp ? 1 : 3));
    Uint8List? prepared;
    if (pp && ppProfile == PpImageProfile.paddle) {
      final grayscale = Uint8List(pixels);
      for (var i = 0; i < pixels; i++) {
        grayscale[i] = rgba.getUint8(i * 4);
      }
      prepared = await Isolate.run(() => preparePpRaster(grayscale, imageSide));
    }
    for (var i = 0; i < pixels; i++) {
      final gray = rgba.getUint8(i * 4);
      if (pp) {
        values[i] = normalizePpPixel(prepared?[i] ?? (255 - gray));
      } else {
        final value = gray / 127.5 - 1;
        values[i] = value;
        values[i + pixels] = value;
        values[i + 2 * pixels] = value;
      }
    }
    timingsMs?['preprocesamiento'] = watch.elapsedMicroseconds / 1000;
    return values;
  } finally {
    image.dispose();
  }
}
