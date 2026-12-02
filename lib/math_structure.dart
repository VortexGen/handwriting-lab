/// A conservative transcription parser. The tree preserves operand order,
/// grouping, identifiers and operators. Unsupported syntax has no tree.
Object? mathStructure(String source) {
  try {
    return _Parser(source).parse();
  } on FormatException {
    return null;
  }
}

class _Parser {
  _Parser(String source)
    : tokens = RegExp(r'\\[a-zA-Z]+|\\[ ,;!]|\d+(?:\.\d+)?|[a-zA-Z]+|[^\s]')
          .allMatches(source)
          .map((match) => match.group(0)!)
          .where(
            (token) => !{
              r'\ ',
              r'\,',
              r'\;',
              r'\!',
              r'\left',
              r'\right',
            }.contains(token),
          )
          .map(
            (token) =>
                const {
                  '÷': '/',
                  '×': '*',
                  '·': '*',
                  '−': '-',
                  r'\times': '*',
                  r'\cdot': '*',
                  r'\div': '/',
                  r'\sqrt': 'sqrt',
                  r'\sin': 'sin',
                  r'\cos': 'cos',
                  r'\log': 'log',
                  r'\pi': 'pi',
                  'π': 'pi',
                }[token] ??
                token,
          )
          .toList();

  final List<String> tokens;
  int index = 0;
  String? get peek => index < tokens.length ? tokens[index] : null;
  static final number = RegExp(r'^\d+(?:\.\d+)?$');
  static final identifier = RegExp(r'^[a-zA-Z]+$');
  static const precedence = {'=': 1, '+': 2, '-': 2, '*': 3, '/': 3, '^': 5};
  static const functions = {'sqrt', 'sin', 'cos', 'log'};

  Object parse() {
    final tree = expression(1, 0);
    if (peek != null) throw const FormatException('Símbolos sobrantes.');
    return tree;
  }

  Object expression(int min, int depth) {
    if (depth > 64) {
      throw const FormatException('Expresión demasiado profunda.');
    }
    var left = atom(depth);
    while (peek != null) {
      final token = peek!;
      final implicit =
          token == '(' ||
          token == '{' ||
          identifier.hasMatch(token) ||
          token == r'\frac' ||
          token == r'\mathrm';
      final op = implicit ? '*' : token;
      final level = precedence[op] ?? 0;
      if (level < min) break;
      if (!implicit) index++;
      final right = expression(level + (op == '^' ? 0 : 1), depth + 1);
      left = [op, left, right];
    }
    return left;
  }

  Object group(String close, int depth) {
    final value = expression(1, depth + 1);
    if (peek != close) throw const FormatException('Falta delimitador.');
    index++;
    return value;
  }

  Object braces(int depth) {
    if (peek != '{') throw const FormatException('Faltan llaves.');
    index++;
    return group('}', depth);
  }

  Object atom(int depth) {
    final token = peek;
    if (token == null) throw const FormatException('Falta operando.');
    index++;
    if (token == '(' || token == '{') {
      return group(token == '(' ? ')' : '}', depth);
    }
    if (token == r'\frac') return ['/', braces(depth), braces(depth)];
    if (token == r'\mathrm') return braces(depth);
    if (token == '-' || token == '+') {
      return ['unary', token, expression(4, depth + 1)];
    }
    if (functions.contains(token) && (peek == '(' || peek == '{')) {
      final open = peek;
      index++;
      return ['call', token, group(open == '(' ? ')' : '}', depth)];
    }
    if (number.hasMatch(token)) return ['number', token];
    if (identifier.hasMatch(token)) return ['identifier', token];
    throw const FormatException('Símbolo no contemplado.');
  }
}
