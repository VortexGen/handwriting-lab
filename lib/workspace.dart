import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'golden.dart';
import 'ink.dart';
import 'models/model_runner.dart';

enum ModelBundle {
  pp('PP-FormulaNet-S v2', 'pp', String.fromEnvironment('PP_MODEL_DIR'), {
    'model.onnx': 308743113,
    'tokenizer.json': 1389396,
  }),
  trocr('TrOCR', 'trocr', String.fromEnvironment('TROCR_MODEL_DIR'), {
    'encoder_model.onnx': 344426599,
    'decoder_model.onnx': 1195478750,
    'tokenizer.json': 3558797,
  });

  const ModelBundle(this.label, this.folder, this.externalDir, this.files);
  final String label, folder, externalDir;
  final Map<String, int?> files;

  Future<Directory> _directory() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/models/$folder');
  }

  Future<Map<String, String>> paths() async {
    final directory = await _directory();
    final paths = <String, String>{};
    for (final name in files.keys) {
      final local = File('${directory.path}/$name');
      final file = await local.exists() || externalDir.isEmpty
          ? local
          : File('$externalDir/$name');
      if (!await file.exists()) {
        throw ModelUnavailable('Modelo no instalado: falta $name en $label.');
      }
      await _verifySize(file, name);
      await _verifyDigest(file, name);
      paths[name] = file.path;
    }
    return paths;
  }

  Future<void> _verifySize(File file, String name) async {
    final size = files[name];
    final actual = await file.length();
    if (actual == 0 || (size != null && size != actual)) {
      throw FormatException(
        '$name: tamaño $actual B; se esperaban ${size ?? 'más de 0'} B.',
      );
    }
  }

  static const ppHashes = {
    'model.onnx':
        'b44b1112caaa45609cc1b2abdb495b976e846cf20ec65306ccbb64a05bf7b18d',
    'tokenizer.json':
        '5f25bb5f4f4ebc32b18a600406be5c52329e4e265df56d6c2f2313b507d274d7',
  };

  static const trocrRevision = 'cdc13b093c439bb894fd11d8bbd8d237ed16a257';
  static const trocrHashes = {
    'encoder_model.onnx':
        'c254c606233a8cb5523ffb16eb92074713b79c9b52e77d1579cdcfaef172927e',
    'decoder_model.onnx':
        '697461342091573d56e8dd0d3414e52e01549a44a10801176efbc6e27b56f630',
    'tokenizer.json':
        '1b9891adc13a70625d69e21a0e958ca2ef7ff88a893e617ba150f5209999fb64',
  };

  Future<void> _verifyDigest(File file, String name) async {
    final expected = (this == trocr ? trocrHashes : ppHashes)[name];
    final hash = (await sha256.bind(file.openRead()).first).toString();
    if (hash != expected) {
      throw FormatException('SHA-256 inesperado para $name: $hash.');
    }
  }

  Future<void> install(String name, String source) async {
    if (!files.containsKey(name)) throw ArgumentError.value(name, 'name');
    final dir = await _directory();
    await dir.create(recursive: true);
    final incoming = File(source);
    await _verifySize(incoming, name);
    final staged = File('${dir.path}/$name.partial');
    try {
      await incoming.copy(staged.path);
      await _verifyDigest(staged, name);
      await staged.rename('${dir.path}/$name');
    } finally {
      if (await staged.exists()) await staged.delete();
    }
  }
}

class CaptureStore {
  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return File('${dir.path}/captures.json');
  }

  static Future<Map<String, List<Stroke>>> load() async {
    final file = await _file();
    if (!await file.exists()) return {};
    final map = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return map.map((key, value) => MapEntry(key, readStrokes(value)));
  }

  static Future<void> save(Map<String, List<Stroke>> captures) async {
    final file = await _file();
    final staged = File('${file.path}.partial');
    try {
      await staged.writeAsString(
        jsonEncode(
          captures.map((id, strokes) => MapEntry(id, encodeStrokes(strokes))),
        ),
        flush: true,
      );
      await staged.rename(file.path);
    } finally {
      if (await staged.exists()) await staged.delete();
    }
  }
}

String captureJson(
  List<GoldenCase> cases,
  Map<String, List<Stroke>> captures,
) => const JsonEncoder.withIndent('  ').convert({
  'name': 'handwriting-lab golden set v1',
  'cases': [
    for (final sample in cases) sample.toJson(captures[sample.id] ?? const []),
  ],
});
