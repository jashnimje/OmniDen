import 'dart:convert';

import 'errors.dart';
import 'lexer.dart';

class Macro {
  Macro(this.name, this.body, {this.params, this.variadic = false});

  final String name;
  final List<Token> body;

  /// Null for an object-like macro.
  final List<String>? params;
  final bool variadic;

  bool get functionLike => params != null;
}

/// Asked for each `#include`. Returns the macros the header defines, or
/// throws a [SketchError] when there is no model of the library.
typedef IncludeHandler = Map<String, String> Function(
  String header,
  SourceLoc loc,
);

/// Runs the C preprocessor over sketch tokens: `#define` (object and
/// function-like), `#undef`, `#if` and its family, `#include` of the
/// supported libraries, and `#error`.
class Preprocessor {
  Preprocessor({required this.onInclude});

  final IncludeHandler onInclude;
  final Map<String, Macro> macros = {};

  /// The headers the sketch included, in order.
  final List<String> includes = [];

  /// Adds `#define` lines given as text, such as a board's macros.
  void defineAll(Map<String, String> defs) {
    for (final e in defs.entries) {
      define(e.key, e.value);
    }
  }

  void define(String nameAndParams, String body) {
    final toks = Lexer('#define $nameAndParams $body\n').lex();
    _directive(toks.sublist(0, toks.length - 1));
  }

  List<Token> run(List<Token> tokens) {
    final out = <Token>[];
    final text = <Token>[];
    // Each entry: is this branch active, has any branch of the group been
    // taken, and was the enclosing region active.
    final stack = <_Cond>[];
    bool active() => stack.every((c) => c.active);
    var i = 0;
    while (i < tokens.length) {
      final t = tokens[i];
      if (t.kind == TokKind.eof) break;
      if (t.isPunct('#') && t.startOfLine) {
        final line = <Token>[];
        var j = i;
        while (j < tokens.length &&
            tokens[j].kind != TokKind.eof &&
            tokens[j].logicalLine == t.logicalLine &&
            (j == i || !tokens[j].startOfLine)) {
          line.add(tokens[j]);
          j++;
        }
        i = j;
        final name = line.length > 1 ? line[1].text : '';
        switch (name) {
          case 'if' || 'ifdef' || 'ifndef':
            if (!active()) {
              stack.add(_Cond(false, true));
              continue;
            }
            final v = _condition(name, line);
            stack.add(_Cond(v, v));
          case 'elif':
            if (stack.isEmpty) _fail('#elif without #if', t.loc);
            final c = stack.removeLast();
            if (c.taken || !active()) {
              stack.add(_Cond(false, true));
            } else {
              final v = _condition('if', line);
              stack.add(_Cond(v, v));
            }
          case 'else':
            if (stack.isEmpty) _fail('#else without #if', t.loc);
            final c = stack.removeLast();
            stack.add(_Cond(!c.taken, true));
          case 'endif':
            if (stack.isEmpty) _fail('#endif without #if', t.loc);
            stack.removeLast();
          default:
            if (!active()) continue;
            out.addAll(_expand(text));
            text.clear();
            _directive(line);
        }
        continue;
      }
      if (active()) text.add(t);
      i++;
    }
    if (stack.isNotEmpty) {
      _fail(
        'An #if has no matching #endif.',
        tokens.isEmpty ? SourceLoc.none : tokens.last.loc,
      );
    }
    out.addAll(_expand(text));
    out.add(
      tokens.last.kind == TokKind.eof
          ? tokens.last
          : Token(TokKind.eof, '', SourceLoc.none),
    );
    return out;
  }

  Never _fail(String msg, SourceLoc loc) =>
      throw SketchError(SketchErrorKind.preprocessor, msg, loc);

  void _directive(List<Token> line) {
    if (line.length < 2) return; // a lone '#'
    final d = line[1];
    final rest = line.sublist(2);
    switch (d.text) {
      case 'define':
        if (rest.isEmpty || rest[0].kind != TokKind.ident) {
          _fail('#define needs a name.', d.loc);
        }
        final name = rest[0].text;
        if (rest.length > 1 && rest[1].isPunct('(') && !rest[1].spaceBefore) {
          final params = <String>[];
          var variadic = false;
          var k = 2;
          while (k < rest.length && !rest[k].isPunct(')')) {
            final p = rest[k];
            if (p.isPunct('...')) {
              variadic = true;
              params.add('__VA_ARGS__');
            } else if (p.kind == TokKind.ident) {
              params.add(p.text);
            } else if (!p.isPunct(',')) {
              _fail('The macro $name has a bad parameter list.', p.loc);
            }
            k++;
          }
          if (k >= rest.length) {
            _fail('The macro $name is missing a closing ).', d.loc);
          }
          macros[name] = Macro(
            name,
            rest.sublist(k + 1),
            params: params,
            variadic: variadic,
          );
        } else {
          macros[name] = Macro(name, rest.sublist(1));
        }
      case 'undef':
        if (rest.isNotEmpty) macros.remove(rest[0].text);
      case 'include':
        final header = _headerName(rest, d.loc);
        includes.add(header);
        final defs = onInclude(header, d.loc);
        defineAll(defs);
      case 'error':
        final msg = rest
            .map(
              (t) => t.kind == TokKind.stringLit ? latin1Safe(t.bytes) : t.text,
            )
            .join(' ');
        _fail('The sketch stops here with #error: $msg', d.loc);
      case 'warning' || 'pragma' || 'line' || 'ident':
        return;
      default:
        _fail('Unknown directive #${d.text}.', d.loc);
    }
  }

  String _headerName(List<Token> rest, SourceLoc loc) {
    if (rest.isEmpty) _fail('#include needs a file name.', loc);
    if (rest[0].kind == TokKind.stringLit) {
      final name = latin1Safe(rest[0].bytes);
      return '"$name"';
    }
    if (rest[0].isPunct('<')) {
      final sb = StringBuffer();
      for (var k = 1; k < rest.length && !rest[k].isPunct('>'); k++) {
        sb.write(rest[k].text);
      }
      return sb.toString();
    }
    _fail('#include needs a file name in <> or "".', loc);
  }

  bool _condition(String kind, List<Token> line) {
    final rest = line.sublist(2);
    if (kind == 'ifdef' || kind == 'ifndef') {
      if (rest.isEmpty) _fail('#$kind needs a name.', line[1].loc);
      final has = macros.containsKey(rest[0].text);
      return kind == 'ifdef' ? has : !has;
    }
    // Replace defined(X) before expanding anything else.
    final pre = <Token>[];
    for (var k = 0; k < rest.length; k++) {
      final t = rest[k];
      if (t.isIdent('defined')) {
        String? name;
        if (k + 1 < rest.length && rest[k + 1].isPunct('(')) {
          if (k + 3 < rest.length && rest[k + 3].isPunct(')')) {
            name = rest[k + 2].text;
            k += 3;
          }
        } else if (k + 1 < rest.length) {
          name = rest[k + 1].text;
          k += 1;
        }
        if (name == null) _fail('defined needs a name.', t.loc);
        pre.add(
          Token(
            TokKind.intLit,
            macros.containsKey(name) ? '1' : '0',
            t.loc,
            intValue: macros.containsKey(name) ? 1 : 0,
          ),
        );
      } else if (t.isIdent('__has_include')) {
        // Skip the argument; the interpreter answers no.
        var depth = 0;
        k++;
        while (k < rest.length) {
          if (rest[k].isPunct('(')) depth++;
          if (rest[k].isPunct(')')) {
            depth--;
            if (depth == 0) break;
          }
          k++;
        }
        pre.add(Token(TokKind.intLit, '0', t.loc));
      } else {
        pre.add(t);
      }
    }
    final expanded = _expand(pre);
    final ev = _CondEval(expanded, line[1].loc);
    final v = ev.parse();
    return v != 0;
  }

  /// Expands every macro in [input].
  List<Token> _expand(List<Token> input) {
    final out = <Token>[];
    // A stack with the next token at the end.
    final stack = input.reversed.toList();
    while (stack.isNotEmpty) {
      final t = stack.removeLast();
      if (t.kind != TokKind.ident) {
        out.add(t);
        continue;
      }
      final special = _special(t);
      if (special != null) {
        out.add(special);
        continue;
      }
      final m = macros[t.text];
      if (m == null || t.hidden.contains(t.text)) {
        out.add(t);
        continue;
      }
      List<List<Token>>? args;
      if (m.functionLike) {
        if (stack.isEmpty || !stack.last.isPunct('(')) {
          out.add(t);
          continue;
        }
        stack.removeLast();
        args = _collectArgs(stack, m, t.loc);
      }
      final hidden = {...t.hidden, m.name};
      final expansion = _substitute(m, args, t, hidden);
      for (var k = expansion.length - 1; k >= 0; k--) {
        stack.add(expansion[k]);
      }
    }
    return out;
  }

  Token? _special(Token t) {
    switch (t.text) {
      case '__LINE__':
        return Token(
          TokKind.intLit,
          '${t.loc.line}',
          t.loc,
          intValue: t.loc.line,
        );
      case '__FILE__':
        return Token(
          TokKind.stringLit,
          '"sketch.ino"',
          t.loc,
          bytes: 'sketch.ino'.codeUnits,
        );
      case '__DATE__':
        return Token(
          TokKind.stringLit,
          '"Dec  7 2026"',
          t.loc,
          bytes: 'Dec  7 2026'.codeUnits,
        );
      case '__TIME__':
        return Token(
          TokKind.stringLit,
          '"12:00:00"',
          t.loc,
          bytes: '12:00:00'.codeUnits,
        );
    }
    return null;
  }

  List<List<Token>> _collectArgs(List<Token> stack, Macro m, SourceLoc loc) {
    final args = <List<Token>>[[]];
    var depth = 0;
    while (true) {
      if (stack.isEmpty || stack.last.kind == TokKind.eof) {
        _fail('The call to macro ${m.name} is missing its closing ).', loc);
      }
      final t = stack.removeLast();
      if (t.isPunct('(')) {
        depth++;
      } else if (t.isPunct(')')) {
        if (depth == 0) break;
        depth--;
      } else if (t.isPunct(',') && depth == 0) {
        final inVariadic = m.variadic && args.length >= m.params!.length;
        if (!inVariadic) {
          args.add([]);
          continue;
        }
      }
      args.last.add(t);
    }
    final params = m.params!;
    if (params.isEmpty && args.length == 1 && args[0].isEmpty) return [];
    if (m.variadic && args.length == params.length - 1) args.add([]);
    if (args.length != params.length) {
      _fail(
        'The macro ${m.name} takes ${params.length} argument${params.length == 1 ? '' : 's'}, '
        'but ${args.length} ${args.length == 1 ? 'was' : 'were'} given.',
        loc,
      );
    }
    return args;
  }

  List<Token> _substitute(
    Macro m,
    List<List<Token>>? args,
    Token at,
    Set<String> hidden,
  ) {
    Token place(Token t, {bool? space}) {
      final c = t.copyAt(at.loc, spaceBefore: space);
      c.hidden = {...t.hidden, ...hidden};
      return c;
    }

    final params = m.params ?? const <String>[];
    int paramIndex(Token t) =>
        t.kind == TokKind.ident ? params.indexOf(t.text) : -1;
    final body = m.body;
    final result = <Token>[];
    final expandedArgs = <int, List<Token>>{};
    for (var k = 0; k < body.length; k++) {
      final t = body[k];
      if (m.functionLike &&
          t.isPunct('#') &&
          k + 1 < body.length &&
          paramIndex(body[k + 1]) >= 0) {
        final arg = args![paramIndex(body[k + 1])];
        final s = _spell(arg);
        result.add(
          Token(
            TokKind.stringLit,
            jsonEncode(s),
            at.loc,
            bytes: s.codeUnits,
            spaceBefore: t.spaceBefore,
          ),
        );
        k++;
        continue;
      }
      final pasteNext = k + 1 < body.length && body[k + 1].isPunct('##');
      final pastePrev = k > 0 && body[k - 1].isPunct('##');
      if (t.isPunct('##')) continue;
      final pi = paramIndex(t);
      if (pi >= 0 && m.functionLike) {
        final raw = args![pi];
        final use = (pasteNext || pastePrev)
            ? raw
            : (expandedArgs[pi] ??= _expand(raw));
        var first = true;
        for (final a in use) {
          result.add(place(a, space: first ? t.spaceBefore : a.spaceBefore));
          first = false;
        }
        if (pastePrev && result.length >= 2 && use.isNotEmpty) {
          _paste(result, result.length - use.length, at);
        }
        continue;
      }
      result.add(place(t));
      if (pastePrev && result.length >= 2) {
        _paste(result, result.length - 1, at);
      }
    }
    return result;
  }

  /// Joins the token before [index] with the token at [index].
  void _paste(List<Token> result, int index, Token at) {
    if (index <= 0) return;
    final left = result[index - 1];
    final right = result[index];
    final joined = Lexer('${left.text}${right.text}').lex();
    if (joined.length != 2) {
      _fail(
        'Pasting "${left.text}" and "${right.text}" with ## does not give one token.',
        at.loc,
      );
    }
    final t = joined[0].copyAt(at.loc, spaceBefore: left.spaceBefore);
    t.hidden = left.hidden;
    result.replaceRange(index - 1, index + 1, [t]);
  }

  String _spell(List<Token> toks) {
    final sb = StringBuffer();
    for (var k = 0; k < toks.length; k++) {
      if (k > 0 && toks[k].spaceBefore) sb.write(' ');
      sb.write(toks[k].text);
    }
    return sb.toString();
  }
}

/// Text of string literal bytes, keeping each byte as one character.
String latin1Safe(List<int> bytes) => String.fromCharCodes(bytes);

class _Cond {
  _Cond(this.active, this.taken);
  final bool active;
  final bool taken;
}

/// Evaluates the integer expression of an `#if`.
class _CondEval {
  _CondEval(this.toks, this.loc);

  final List<Token> toks;
  final SourceLoc loc;
  int _i = 0;

  Token? get _peek => _i < toks.length ? toks[_i] : null;

  bool _eat(String p) {
    if (_peek?.isPunct(p) ?? false) {
      _i++;
      return true;
    }
    return false;
  }

  Never _bad() => throw SketchError(
    SketchErrorKind.preprocessor,
    'This #if condition is not a whole-number expression the preprocessor understands.',
    _peek?.loc ?? loc,
  );

  int parse() {
    if (toks.isEmpty) _bad();
    final v = _ternary();
    if (_i != toks.length) _bad();
    return v.$1;
  }

  // Each value is (bits, unsigned). C evaluates #if in intmax_t, or in
  // uintmax_t once an operand is unsigned: -1 > 0u is true.
  (int, bool) _ternary() {
    final c = _binary(0);
    if (_eat('?')) {
      final a = _ternary();
      if (!_eat(':')) _bad();
      final b = _ternary();
      final u = a.$2 || b.$2;
      return c.$1 != 0 ? (a.$1, u) : (b.$1, u);
    }
    return c;
  }

  static const _levels = [
    ['||'],
    ['&&'],
    ['|'],
    ['^'],
    ['&'],
    ['==', '!='],
    ['<', '>', '<=', '>='],
    ['<<', '>>'],
    ['+', '-'],
    ['*', '/', '%'],
  ];

  static BigInt _big(int v) => BigInt.from(v).toUnsigned(64);

  static final _maxSigned = (BigInt.one << 63) - BigInt.one;

  /// Whether the integer literal [text] is more than intmax_t holds.
  static bool _pastSigned(String text) {
    final t = text.toLowerCase().replaceAll(RegExp(r'[ul]+$'), '');
    final v = t.startsWith('0x')
        ? BigInt.tryParse(t.substring(2), radix: 16)
        : t.startsWith('0b')
        ? BigInt.tryParse(t.substring(2), radix: 2)
        : t.length > 1 && t.startsWith('0')
        ? BigInt.tryParse(t.substring(1), radix: 8)
        : BigInt.tryParse(t);
    return v != null && v > _maxSigned;
  }

  (int, bool) _binary(int level) {
    if (level >= _levels.length) return _unary();
    var v = _binary(level + 1);
    while (true) {
      final t = _peek;
      if (t == null ||
          t.kind != TokKind.punct ||
          !_levels[level].contains(t.text)) {
        return v;
      }
      _i++;
      final r = _binary(level + 1);
      final (x, xu) = v;
      final (y, yu) = r;
      // Shifts keep the left operand's type; the rest use both.
      final u = t.text == '<<' || t.text == '>>' ? xu : xu || yu;
      int cmp() => u ? _big(x).compareTo(_big(y)) : x.compareTo(y);
      Never div0() => throw SketchError(
        SketchErrorKind.preprocessor,
        'Division by zero in #if.',
        t.loc,
      );
      final out = switch (t.text) {
        '||' => (x != 0 || y != 0) ? 1 : 0,
        '&&' => (x != 0 && y != 0) ? 1 : 0,
        '|' => x | y,
        '^' => x ^ y,
        '&' => x & y,
        '==' => x == y ? 1 : 0,
        '!=' => x != y ? 1 : 0,
        '<' => cmp() < 0 ? 1 : 0,
        '>' => cmp() > 0 ? 1 : 0,
        '<=' => cmp() <= 0 ? 1 : 0,
        '>=' => cmp() >= 0 ? 1 : 0,
        '<<' => x << y,
        '>>' => u ? x >>> y : x >> y,
        '+' => x + y,
        '-' => x - y,
        '*' => x * y,
        '/' =>
          y == 0
              ? div0()
              : u
              ? (_big(x) ~/ _big(y)).toSigned(64).toInt()
              : x ~/ y,
        _ =>
          y == 0
              ? div0()
              : u
              ? _big(x).remainder(_big(y)).toSigned(64).toInt()
              : x.remainder(y),
      };
      // A comparison or logical result is a plain int.
      final logical = const {
        '||', '&&', '==', '!=', '<', '>', '<=', '>=', //
      }.contains(t.text);
      v = (out, logical ? false : u);
    }
  }

  (int, bool) _unary() {
    final t = _peek;
    if (t == null) _bad();
    if (_eat('!')) return (_unary().$1 == 0 ? 1 : 0, false);
    if (_eat('-')) {
      final (x, u) = _unary();
      return (-x, u);
    }
    if (_eat('+')) return _unary();
    if (_eat('~')) {
      final (x, u) = _unary();
      return (~x, u);
    }
    if (_eat('(')) {
      final v = _ternary();
      if (!_eat(')')) _bad();
      return v;
    }
    _i++;
    switch (t.kind) {
      case TokKind.intLit:
        // A literal too big for intmax_t is a uintmax_t, as in GCC.
        return (t.intValue, t.unsignedSuffix || _pastSigned(t.text));
      case TokKind.charLit:
        return (t.intValue, t.unsignedSuffix);
      case TokKind.ident:
        return (t.text == 'true' ? 1 : 0, false);
      default:
        _bad();
    }
  }
}
