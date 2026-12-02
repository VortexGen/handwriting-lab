import 'dart:math' as math;
import 'dart:typed_data';

/// The PaddleX monochrome path: crop, two aspect-preserving resizes, black pad.
Uint8List preparePpRaster(Uint8List grayscale, int side) {
  var low = 255, high = 0;
  for (final pixel in grayscale) {
    low = math.min(low, pixel);
    high = math.max(high, pixel);
  }
  if (low == high) return Uint8List.fromList(grayscale);

  var left = side, top = side, right = 0, bottom = 0;
  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      if ((grayscale[y * side + x] - low) * 255 < (high - low) * 200) {
        left = math.min(left, x);
        top = math.min(top, y);
        right = math.max(right, x + 1);
        bottom = math.max(bottom, y + 1);
      }
    }
  }
  final width = right - left;
  final height = bottom - top;
  final crop = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    crop.setRange(
      y * width,
      (y + 1) * width,
      grayscale,
      (top + y) * side + left,
    );
  }

  final largeWidth = math.max(side, side * width ~/ height);
  final largeHeight = math.max(side, side * height ~/ width);
  final aspect = largeWidth / largeHeight;
  final outputWidth = aspect >= 1
      ? side
      : _roundAspect(side * aspect, (n) => (aspect - n / side).abs());
  final outputHeight = aspect <= 1
      ? side
      : _roundAspect(
          side / aspect,
          (n) => n == 0 ? 0 : (aspect - side / n).abs(),
        );

  final large = _resize(crop, width, height, largeWidth, largeHeight);
  final reduceX = math.max(1, largeWidth ~/ (outputWidth * 2));
  final reduceY = math.max(1, largeHeight ~/ (outputHeight * 2));
  final reducedWidth = (largeWidth + reduceX - 1) ~/ reduceX;
  final reducedHeight = (largeHeight + reduceY - 1) ~/ reduceY;
  final reduced = reduceX == 1 && reduceY == 1
      ? large
      : _reduce(
          large,
          largeWidth,
          largeHeight,
          reduceX,
          reduceY,
          reducedWidth,
          reducedHeight,
        );
  final resized = _resize(
    reduced,
    reducedWidth,
    reducedHeight,
    outputWidth,
    outputHeight,
    cubic: true,
    boxWidth: largeWidth / reduceX,
    boxHeight: largeHeight / reduceY,
  );
  final frame = Uint8List(side * side);
  final x = (side - outputWidth) ~/ 2;
  final y = (side - outputHeight) ~/ 2;
  for (var row = 0; row < outputHeight; row++) {
    final start = (y + row) * side + x;
    frame.setRange(start, start + outputWidth, resized, row * outputWidth);
  }
  return frame;
}

int _roundAspect(double value, double Function(int) error) {
  final low = value.floor(), high = value.ceil();
  return math.max(1, error(low) <= error(high) ? low : high);
}

Uint8List _reduce(
  Uint8List pixels,
  int width,
  int height,
  int dx,
  int dy,
  int outW,
  int outH,
) {
  final result = Uint8List(outW * outH);
  for (var y = 0; y < outH; y++) {
    for (var x = 0; x < outW; x++) {
      var sum = 0, count = 0;
      for (var row = y * dy; row < math.min(height, (y + 1) * dy); row++) {
        for (var col = x * dx; col < math.min(width, (x + 1) * dx); col++) {
          sum += pixels[row * width + col];
          count++;
        }
      }
      result[y * outW + x] = (sum / count).round();
    }
  }
  return result;
}

Uint8List _resize(
  Uint8List pixels,
  int width,
  int height,
  int outW,
  int outH, {
  bool cubic = false,
  double? boxWidth,
  double? boxHeight,
}) {
  final horizontal = _resample(
    pixels,
    width,
    height,
    outW,
    boxWidth ?? width.toDouble(),
    cubic,
    false,
  );
  return _resample(
    horizontal,
    height,
    outW,
    outH,
    boxHeight ?? height.toDouble(),
    cubic,
    true,
  );
}

Uint8List _resample(
  Uint8List pixels,
  int input,
  int other,
  int output,
  double extent,
  bool cubic,
  bool vertical,
) {
  if (input == output && extent == input) return pixels;
  const precision = 1 << 22;
  final result = Uint8List(output * other);
  final scale = extent / output;
  final stretch = math.max(1.0, scale);
  final support = (cubic ? 2 : 1) * stretch;
  for (var i = 0; i < output; i++) {
    final center = (i + .5) * scale;
    final start = math.max(0, (center - support + .5).toInt());
    final end = math.min(input, (center + support + .5).toInt());
    final weights = <double>[
      for (var j = start; j < end; j++)
        _kernel(((j - center + .5) / stretch).abs(), cubic),
    ];
    final total = weights.fold(0.0, (sum, weight) => sum + weight);
    final fixed = weights
        .map((weight) => (weight * precision / total).round())
        .toList();
    for (var j = 0; j < other; j++) {
      var sum = precision ~/ 2;
      for (var k = 0; k < fixed.length; k++) {
        final source = vertical
            ? (start + k) * other + j
            : j * input + start + k;
        sum += pixels[source] * fixed[k];
      }
      result[vertical ? i * other + j : j * output + i] = (sum >> 22).clamp(
        0,
        255,
      );
    }
  }
  return result;
}

double _kernel(double x, bool cubic) {
  if (!cubic) return math.max(1 - x, 0);
  if (x < 1) return ((1.5 * x - 2.5) * x) * x + 1;
  if (x < 2) return (((-.5 * x + 2.5) * x - 4) * x) + 2;
  return 0;
}
