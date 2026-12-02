import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:handwriting_lab/ink.dart';
import 'package:handwriting_lab/models/tokenizer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final directory = Platform.environment['LAB_PARITY_DIRECTORY'];
  final bundle = Platform.environment['LAB_TROCR_BUNDLE'];
  final report = Platform.environment['LAB_TROCR_CPU_REPORT'];

  test(
    'export Flutter raster and model tensors for Python parity',
    () async {
      const strokes = [
        [
          InkPoint(10, 20, .6, 1000, 'synthetic'),
          InkPoint(10, 45, .6, 2000, 'synthetic'),
        ],
        [
          InkPoint(22, 32, .7, 3000, 'synthetic'),
          InkPoint(37, 32, .7, 4000, 'synthetic'),
        ],
        [
          InkPoint(30, 25, .7, 5000, 'synthetic'),
          InkPoint(30, 40, .7, 6000, 'synthetic'),
        ],
        [
          InkPoint(48, 20, .6, 7000, 'synthetic'),
          InkPoint(48, 45, .6, 8000, 'synthetic'),
        ],
      ];
      final output = await Directory(directory!).create(recursive: true);
      final image = await renderInk(strokes);
      try {
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await File(
          '${output.path}/flutter.png',
        ).writeAsBytes(png.buffer.asUint8List());
      } finally {
        image.dispose();
      }
      for (final (name, pp, profile) in [
        ('pp', true, PpImageProfile.original),
        ('pp-paddle', true, PpImageProfile.paddle),
        ('trocr', false, PpImageProfile.original),
      ]) {
        final values = await imageTensor(strokes, pp: pp, ppProfile: profile);
        final bytes = ByteData(values.length * 4);
        for (var i = 0; i < values.length; i++) {
          bytes.setFloat32(i * 4, values[i], Endian.little);
        }
        await File(
          '${output.path}/$name.f32',
        ).writeAsBytes(bytes.buffer.asUint8List());
        final expected = Platform.environment['LAB_PP_EXPECTED_TENSOR'];
        if (name == 'pp-paddle' && expected != null) {
          final reference = ByteData.sublistView(
            await File(expected).readAsBytes(),
          );
          expect(reference.lengthInBytes, bytes.lengthInBytes);
          var maxError = 0.0;
          for (var i = 0; i < values.length; i++) {
            final delta =
                (values[i] - reference.getFloat32(i * 4, Endian.little)).abs();
            if (delta > maxError) maxError = delta;
          }
          expect(maxError, lessThan(1e-6));
        }
      }
    },
    skip: directory == null,
  );

  test(
    'Dart decodes the real TrOCR CPU token IDs like Python',
    () async {
      final tokenizer = await ByteLevelTokenizer.load('$bundle/tokenizer.json');
      final generation =
          jsonDecode(
                await File('$bundle/generation_config.json').readAsString(),
              )
              as Map;
      final data = jsonDecode(await File(report!).readAsString()) as Map;
      final runs = data['runs'] as List;
      expect(runs, isNotEmpty);
      for (final run in runs.cast<Map>()) {
        expect(run['eos'], true);
        expect(
          tokenizer.decodeGeneration(
            (run['tokens'] as List).cast<int>(),
            leadingToken: generation['decoder_start_token_id'] as int,
            eos: generation['eos_token_id'] as int,
            generatedBos: generation['bos_token_id'] as int,
          ),
          run['text'],
        );
      }
    },
    skip: bundle == null || report == null,
  );
  final ppTokenizer = Platform.environment['LAB_PP_TOKENIZER'];
  final ppReport = Platform.environment['LAB_PP_TOKENIZER_REPORT'];
  test(
    'Dart matches Python on the recovered historical PP tokenizer',
    () async {
      final tokenizer = await ByteLevelTokenizer.load(ppTokenizer!);
      final reference = jsonDecode(await File(ppReport!).readAsString()) as Map;
      for (final run in (reference['runs'] as List).cast<Map>()) {
        expect(
          tokenizer.decodeGeneration(
            (run['tokens'] as List).cast<int>(),
            leadingToken: reference['bos'] as int,
            leadingTokenLimit: 3,
            eos: reference['eos'] as int,
            pad: reference['pad'] as int,
          ),
          run['text'],
        );
      }
    },
    skip: ppTokenizer == null || ppReport == null,
  );
}
