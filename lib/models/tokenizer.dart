import 'dart:convert';
import 'dart:io';

import 'model_runner.dart';

class ByteLevelTokenizer {
  ByteLevelTokenizer._(this._tokens, this._special);

  static Future<ByteLevelTokenizer> load(String path) async {
    final json = jsonDecode(await File(path).readAsString()) as Map;
    final decoder = json['decoder'];
    if (decoder is! Map || decoder['type'] != 'ByteLevel') {
      throw const FormatException(
        'Se requiere un tokenizer.json con decoder ByteLevel.',
      );
    }
    final vocab = (json['model'] as Map)['vocab'] as Map;
    final tokens = {
      for (final entry in vocab.entries)
        entry.value as int: entry.key as String,
    };
    final special = <int>{};
    for (final entry in json['added_tokens'] as List? ?? const []) {
      final token = entry as Map;
      final id = token['id'] as int;
      tokens[id] = token['content'] as String;
      if (token['special'] == true) special.add(id);
    }
    return ByteLevelTokenizer._(tokens, special);
  }

  static final Map<int, int> _bytes = _buildBytes();
  final Map<int, String> _tokens;
  final Set<int> _special;

  static Map<int, int> _buildBytes() {
    final map = <int, int>{};
    var extra = 256;
    for (var byte = 0; byte < 256; byte++) {
      final direct =
          (byte >= 33 && byte <= 126) ||
          (byte >= 161 && byte <= 172) ||
          (byte >= 174 && byte <= 255);
      map[direct ? byte : extra++] = byte;
    }
    return map;
  }

  int specialId(String token) => _special.firstWhere(
    (id) => _tokens[id] == token,
    orElse: () => throw FormatException('Falta el token especial $token.'),
  );

  String decode(Iterable<int> ids) {
    final bytes = <int>[];
    for (final id in ids) {
      final token = _tokens[id];
      if (token == null || token == '<unk>') {
        throw FormatException('Id desconocido en tokenizer: $id.');
      }
      if (_special.contains(id)) continue;
      final mapped = token.runes.map((rune) => _bytes[rune]).toList();
      // Hugging Face ByteLevel falls back to raw bytes for the entire token.
      bytes.addAll(
        mapped.contains(null) ? utf8.encode(token) : mapped.cast<int>(),
      );
    }
    return utf8.decode(bytes);
  }

  String decodeGeneration(
    List<int> ids, {
    required int eos,
    int? leadingToken,
    int? pad,
    int? generatedBos,
    int leadingTokenLimit = 1,
  }) {
    var start = 0;
    while (start < ids.length &&
        start < leadingTokenLimit &&
        ids[start] == leadingToken) {
      start++;
    }
    if (generatedBos != null &&
        start < ids.length &&
        ids[start] == generatedBos) {
      start++;
    }
    final end = ids.indexOf(eos, start);
    if (end == -1) {
      throw GenerationFailure('Secuencia incompleta', 'Falta EOS ($eos).', ids);
    }
    final content = ids.sublist(start, end);
    if (content.any(_special.contains) ||
        ids.skip(end + 1).any((id) => id != pad && id != eos)) {
      throw GenerationFailure(
        'Salida inválida',
        'Tokens especiales fuera de posición.',
        ids,
      );
    }
    try {
      final text = decode(content);
      if (text.trim().isEmpty || _hasRepetition(content)) {
        throw const FormatException('Generación vacía o repetitiva.');
      }
      return text;
    } on FormatException catch (error) {
      throw GenerationFailure('Salida inválida', error.message, ids);
    }
  }

  bool _hasRepetition(List<int> ids) {
    // Catch sustained periodic output even when a short prefix is meaningful.
    for (var width = 1; width <= 8; width++) {
      var repetitions = 0;
      for (var i = width; i < ids.length; i++) {
        repetitions = ids[i] == ids[i - width] ? repetitions + 1 : 0;
        if (repetitions >= width * 31) return true;
      }
    }
    return false;
  }
}
