import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';

import 'ink.dart';

class InkCanvas extends StatefulWidget {
  const InkCanvas({
    super.key,
    required this.strokes,
    required this.onStroke,
    required this.finger,
    required this.enabled,
  });
  final List<Stroke> strokes;
  final ValueChanged<Stroke> onStroke;
  final bool finger, enabled;

  @override
  State<InkCanvas> createState() => _InkCanvasState();
}

class _InkCanvasState extends State<InkCanvas> {
  int? _pointer;
  var _pen = false;
  Stroke _active = [];

  bool _isPen(PointerEvent event) =>
      event.kind == PointerDeviceKind.stylus ||
      event.kind == PointerDeviceKind.invertedStylus;

  InkPoint _point(PointerEvent event) => InkPoint(
    event.localPosition.dx,
    event.localPosition.dy,
    event.pressure,
    event.timeStamp.inMicroseconds,
    event.kind.name,
  );

  void _down(PointerDownEvent event) {
    if (!widget.enabled) return;
    final pen = _isPen(event);
    if (!pen && (!widget.finger || event.kind != PointerDeviceKind.touch)) {
      return;
    }
    if (_pointer != null && (!pen || _pen)) return;
    setState(() {
      _pointer = event.pointer;
      _pen = pen;
      _active = [_point(event)];
    });
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer || !widget.enabled) return;
    setState(() => _active = [..._active, _point(event)]);
  }

  void _finish(PointerEvent event, {required bool canceled}) {
    if (event.pointer != _pointer) return;
    final stroke = _active;
    if (widget.enabled && !canceled && stroke.isNotEmpty) {
      final up = _point(event);
      if (stroke.last.offset != up.offset) stroke.add(up);
      widget.onStroke(List.unmodifiable(stroke));
    }
    setState(() {
      _pointer = null;
      _active = [];
    });
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(18),
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: (event) => _finish(event, canceled: false),
      onPointerCancel: (event) => _finish(event, canceled: true),
      child: CustomPaint(
        painter: _SheetPainter(widget.strokes, _active),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

class _SheetPainter extends CustomPainter {
  const _SheetPainter(this.strokes, this.active);
  final List<Stroke> strokes;
  final Stroke active;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(const Color(0xFFFCFDFB), BlendMode.src);
    final dot = Paint()..color = const Color(0xFFC4CFCC);
    for (double y = 16; y < size.height; y += 20) {
      for (double x = 16; x < size.width; x += 20) {
        canvas.drawCircle(Offset(x, y), .7, dot);
      }
    }
    paintInk(canvas, [...strokes, active], const Color(0xFF142D2A));
  }

  @override
  bool shouldRepaint(_SheetPainter oldDelegate) =>
      oldDelegate.strokes != strokes || oldDelegate.active != active;
}
