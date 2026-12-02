import 'dart:convert';
import 'dart:io';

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

  String decode(Iterable<int> ids) {
    final bytes = <int>[];
    for (final id in ids) {
      if (_special.contains(id)) continue;
      final token = _tokens[id];
      if (token == null) {
        throw FormatException('Id desconocido en tokenizer: $id.');
      }
      for (final rune in token.runes) {
        final byte = _bytes[rune];
        if (byte == null) {
          bytes.addAll(utf8.encode(String.fromCharCode(rune)));
        } else {
          bytes.add(byte);
        }
      }
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}
