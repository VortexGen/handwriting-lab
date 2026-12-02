import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:handwriting_lab/golden.dart';
import 'package:handwriting_lab/ink.dart';
import 'package:handwriting_lab/ink_canvas.dart';
import 'package:handwriting_lab/metrics.dart';
import 'package:handwriting_lab/models/cascade_runner.dart';
import 'package:handwriting_lab/models/mlkit_runner.dart';
import 'package:handwriting_lab/models/model_runner.dart';
import 'package:handwriting_lab/models/tokenizer.dart';
import 'package:handwriting_lab/workspace.dart';

InkPoint point(double x, double y) => InkPoint(x, y, 1, 12345, 'stylus');
final cases = readGolden(File('assets/golden-set.json').readAsStringSync());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('render centers cropped black ink on a 384×384 image', () async {
    final image = await renderInk([
      [point(110, 90), point(300, 90)],
    ]);
    try {
      expect(image.width, 384);
      expect(image.height, 384);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      expect(png!.getUint32(0), 0x89504E47);
      final rgba = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      expect(rgba.getUint8(0), 255);
      expect(rgba.getUint8((192 * 384 + 192) * 4), 0);
      expect(rgba.getUint8((192 * 384 + 20) * 4), 0);
    } finally {
      image.dispose();
    }
  });

  test(
    'PP grayscale normalizes black background and white foreground',
    () async {
      expect(normalizePpPixel(0), closeTo(-0.7931 / 0.1738, 1e-8));
      expect(normalizePpPixel(255), closeTo((1 - 0.7931) / 0.1738, 1e-8));
      final stroke = [
        [point(20, 25), point(120, 25)],
      ];
      final pp = await imageTensor(stroke, pp: true);
      expect(pp.length, 384 * 384);
      expect(pp.first, closeTo(normalizePpPixel(0), 1e-6));
      expect(pp[192 * 384 + 192], closeTo(normalizePpPixel(255), 1e-6));
      final rgb = await imageTensor(stroke, pp: false);
      expect(rgb.length, 3 * 384 * 384);
      for (var channel = 0; channel < 3; channel++) {
        expect(rgb[channel * 384 * 384], 1);
        expect(rgb[channel * 384 * 384 + 192 * 384 + 192], -1);
      }
    },
  );

  test('golden set preserves 24 cases and saved traces round-trip', () {
    expect(
      cases.map((sample) => sample.id),
      List.generate(24, (i) => 'G${(i + 1).toString().padLeft(2, '0')}'),
    );
    expect(cases.first.text, '200 Nm');
    expect(cases[3].latex, isEmpty);
    final decoded = readGolden(
      captureJson(cases, {
        'G01': [
          [point(10, 12)],
        ],
      }),
    );
    expect(
      decoded.first.strokes.single.single.toJson(),
      point(10, 12).toJson(),
    );
    expect(decoded.last.strokes, isEmpty);
  });

  test('CER, exact Top-1, Top-5 and ExpRate use the selected reference', () {
    expect(characterErrorRate('xxl-y', 'x+1-y'), .4);
    expect(characterErrorRate(' 200\t Nm ', '200 Nm'), 0);
    expect(characterErrorRate('', '√'), 1);
    expect(characterErrorRate('a😀', 'a😁'), .5);
    const format = OutputFormat.text;
    final exact = EvaluationRow(
      sample: cases.first,
      model: 'test',
      format: format,
      candidates: [const ModelResult(' 200  Nm ', null, 10)],
    );
    final alternative = EvaluationRow(
      sample: cases[1],
      model: 'test',
      format: format,
      candidates: [
        const ModelResult('xxl-y', null, 11),
        const ModelResult('x+1-y', null, 11),
      ],
    );
    final missing = EvaluationRow(
      sample: cases[2],
      model: 'test',
      format: format,
      status: 'Sin trazos',
    );
    final textForImage = EvaluationRow(
      sample: cases[3],
      model: 'test',
      format: OutputFormat.latex,
    );
    expect(alternative.exact, false);
    expect(alternative.top5, true);
    expect(alternative.cer, .4);
    expect(textForImage.cer, null);
    expect(expRate([exact, alternative, missing, textForImage]), 50);
    expect(expRate([missing, textForImage]), null);
    expect(resultsCsv([alternative, missing]), contains('G02,operators,test,'));
  });

  test('two crossing straight strokes trigger cascade only without +', () {
    final plus = [
      [point(0, 15), point(30, 15)],
      [point(15, 0), point(15, 30)],
    ];
    expect(validReading(r'\frac{2}{3}'), true);
    expect(validReading('([)]'), false);
    expect(validReading('x😀'), false);
    expect(cascadeTrigger('xxl-y', plus).reason, 'cruz sin +');
    expect(cascadeTrigger('x+1-y', plus).reason, null);
    expect(cascadeTrigger('x-1', [plus.first]).reason, null);
  });

  test(
    'ByteLevel decoding reconstructs UTF-8 bytes and skips special tokens',
    () async {
      final dir = await Directory.systemTemp.createTemp('test-tokenizer-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/tokenizer.json');
      await file.writeAsString(
        jsonEncode({
          'decoder': {'type': 'ByteLevel'},
          'model': {
            'vocab': {'x': 0, 'Ġ': 1, 'Ã': 2, '±': 3},
          },
          'added_tokens': [
            {'id': 4, 'content': '</s>', 'special': true},
            {'id': 5, 'content': '<unk>', 'special': true},
            {'id': 6, 'content': '<s>', 'special': true},
          ],
        }),
      );
      final tokenizer = await ByteLevelTokenizer.load(file.path);
      expect(tokenizer.decode([0, 1, 2, 3, 4]), 'x ñ');
      expect(() => tokenizer.decode([99]), throwsFormatException);
      expect(() => tokenizer.decode([5]), throwsFormatException);
      expect(() => tokenizer.decode([2]), throwsFormatException);
      expect(
        tokenizer.decodeGeneration([4, 0, 4], eos: 4, leadingToken: 4),
        'x',
      );
      expect(
        tokenizer.decodeGeneration(
          [6, 6, 6, 0, 4],
          eos: 4,
          leadingToken: 6,
          leadingTokenLimit: 3,
        ),
        'x',
      );
      expect(
        () => tokenizer.decodeGeneration([0], eos: 4),
        throwsA(
          isA<GenerationFailure>().having((error) => error.ids, 'ids', [0]),
        ),
      );
      expect(
        () => tokenizer.decodeGeneration([...List.filled(32, 0), 4], eos: 4),
        throwsFormatException,
      );
    },
  );

  test(
    'ML Kit forwards raw coordinates and milliseconds and preserves every candidate',
    () async {
      const channel = MethodChannel('google_mlkit_digital_ink_recognizer');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Map<Object?, Object?>? payload;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'vision#manageInkModels') {
          final arguments = call.arguments as Map;
          expect(arguments['model'], 'es-MX');
          return arguments['task'] == 'check' ? true : 'success';
        }
        if (call.method == 'vision#startDigitalInkRecognizer') {
          payload = call.arguments as Map;
          return [
            {'text': '0', 'score': 0.0},
            for (var i = 0; i < 10; i++) {'text': '$i', 'score': i.toDouble()},
          ];
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final runner = MlKitRunner();
      expect(await runner.download('es-MX'), true);
      final results = await runner.recognize([
        [point(3, 4)],
      ], language: 'es-MX');
      expect(results.map((result) => result.text), [
        '0',
        ...List.generate(10, (i) => '$i'),
      ]);
      expect(payload!['model'], 'es-MX');
      expect(payload!['ink'], {
        'strokes': [
          {
            'points': [
              {'x': 3.0, 'y': 4.0, 't': 12},
            ],
          },
        ],
      });
      await runner.close();
    },
  );

  test(
    'cascade preserves ML Kit ranks, origins and alternative errors',
    () async {
      final ml = _Runner('ML Kit', OutputFormat.text, ['200 Nm', '200 mm']);
      final pp = _Runner('PP', OutputFormat.latex, ['5 0 0 0 m0']);
      final trocr = _Runner('TrOCR', OutputFormat.latex, []);
      final result = await CascadeRunner(ml, [pp, trocr]).recognize([
        [point(10, 20)],
      ], 'en-US');
      expect(result.candidates.map((candidate) => candidate.text), [
        '200 Nm',
        '200 mm',
        '5 0 0 0 m0',
      ]);
      expect(result.candidates.map((candidate) => candidate.source), [
        'ML Kit',
        'ML Kit',
        'PP',
      ]);
      expect(result.stages.last.status, 'Salida inválida');
    },
  );

  test('structural scores preserve meaning and count applicable failures', () {
    EvaluationRow row(int index, String reading, {String status = 'OK'}) =>
        EvaluationRow(
          sample: cases[index],
          model: 'test',
          format: OutputFormat.text,
          candidates: status == 'OK' ? [ModelResult(reading, null, 0)] : [],
          status: status,
        );
    expect(row(7, '12 ÷ 3').structural, true);
    expect(row(9, 'x^2+2*x').structural, true);
    expect(row(9, 'x^3+2*x').structural, false);
    expect(row(7, '4').structural, false);
    expect(row(0, '200 mm').structural, false);
    expect(row(17, '10 m/s').structural, true);
    expect(row(21, 'x=5').structural, false);
    expect(
      coverage([
        row(1, 'x+1-y'),
        row(1, '', status: 'Error'),
      ])['exactitud_sobre_aplicables'],
      .5,
    );
  });

  testWidgets('stylus supersedes a finger and ignores a second finger', (
    tester,
  ) async {
    final strokes = <Stroke>[];
    await tester.pumpWidget(
      MaterialApp(
        home: InkCanvas(
          strokes: const [],
          onStroke: strokes.add,
          finger: true,
          enabled: true,
        ),
      ),
    );
    final palm = await tester.startGesture(const Offset(20, 20), pointer: 10);
    final pen = await tester.startGesture(
      const Offset(50, 50),
      pointer: 11,
      kind: ui.PointerDeviceKind.stylus,
    );
    final other = await tester.startGesture(const Offset(25, 20), pointer: 12);
    await pen.moveTo(const Offset(80, 80));
    await palm.up();
    await other.up();
    await pen.up();
    expect(strokes, hasLength(1));
    expect(strokes.single.map((p) => p.deviceKind), everyElement('stylus'));
    expect(strokes.single.last.offset, const Offset(80, 80));
  });
}

class _Runner extends ModelRunner {
  _Runner(this.name, this.format, this.readings);
  @override
  final String name;
  @override
  final OutputFormat format;
  final List<String> readings;

  @override
  Future<List<ModelResult>> recognize(
    List<Stroke> strokes, {
    String language = 'en-US',
  }) async => readings.map((text) => ModelResult(text, null, 0)).toList();
}
