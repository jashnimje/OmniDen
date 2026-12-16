import 'dart:convert';
import 'dart:math' as math;

import 'errors.dart';

enum TokKind {
  ident,
  intLit,
  floatLit,
  charLit,
  stringLit,
  punct,
  eof,

  /// Text the lexer could not read, such as a stray quote. It is an error
  /// only if it survives the preprocessor, as GCC only warns inside
  /// `#if 0`.
  bad,
}

/// One token of sketch source.
class Token {
  Token(
    this.kind,
    this.text,
    this.loc, {
    this.logicalLine = 0,
    this.startOfLine = false,
    this.spaceBefore = false,
    this.intValue = 0,
    this.floatValue = 0,
    this.bytes = const [],
    this.unsignedSuffix = false,
    this.longCount = 0,
    this.floatSuffix = false,
    this.radix = 10,
    this.problem,
  });

  final TokKind kind;
  final String text;
  final SourceLoc loc;

  /// Lines joined by a trailing backslash share one logical line.
  final int logicalLine;
  final bool startOfLine;
  final bool spaceBefore;

  final int intValue;
  final double floatValue;

  /// The bytes of a string literal, without the closing zero.
  final List<int> bytes;
  final bool unsignedSuffix;
  final int longCount;
  final bool floatSuffix;
  final int radix;

  /// Why a [TokKind.bad] token could not be read.
  final SketchError? problem;

  /// Macros already expanded into this token, so they never expand again.
  Set<String> hidden = const {};

  bool isPunct(String p) => kind == TokKind.punct && text == p;
  bool isIdent(String name) => kind == TokKind.ident && text == name;

  Token copyAt(SourceLoc at, {bool? spaceBefore}) {
    final t = Token(
      kind,
      text,
      at,
      logicalLine: logicalLine,
      startOfLine: false,
      spaceBefore: spaceBefore ?? this.spaceBefore,
      intValue: intValue,
      floatValue: floatValue,
      bytes: bytes,
      unsignedSuffix: unsignedSuffix,
      longCount: longCount,
      floatSuffix: floatSuffix,
      radix: radix,
      problem: problem,
    );
    t.hidden = hidden;
    return t;
  }

  @override
  String toString() => text;
}

const _puncts = [
  '>>=', '<<=', '...', '->*', //
  '->', '++', '--', '<<', '>>', '<=', '>=', '==', '!=', '&&', '||', //
  '+=', '-=', '*=', '/=', '%=', '&=', '|=', '^=', '::', '##', //
  '+', '-', '*', '/', '%', '&', '|', '^', '~', '!', '=', '<', '>', //
  '?', ':', ';', ',', '.', '(', ')', '[', ']', '{', '}', '#', //
];

/// Splits sketch source into tokens.
class Lexer {
  Lexer(this.src);

  final String src;
  int _i = 0;
  int _line = 1;
  int _lineStart = 0;
  int _logical = 1;
  bool _bol = true;
  bool _space = false;

  List<Token> lex() {
    final out = <Token>[];
    while (true) {
      _skipSpace();
      if (_i >= src.length) {
        out.add(Token(TokKind.eof, '', SourceLoc(_line, _i - _lineStart + 1)));
        return out;
      }
      final start = _i;
      try {
        out.add(_next());
      } on SketchError catch (e) {
        // Keep the problem as a token and go on from the next line.
        out.add(
          Token(
            TokKind.bad,
            src.substring(start, start + 1),
            e.loc,
            logicalLine: _logical,
            startOfLine: _bol,
            spaceBefore: _space,
            problem: e,
          ),
        );
        if (_i <= start) _i = start + 1;
        while (_i < src.length && src.codeUnitAt(_i) != 0x0A) {
          _i++;
        }
      }
      _bol = false;
      _space = false;
    }
  }

  SourceLoc get _loc => SourceLoc(_line, _i - _lineStart + 1);

  void _newline() {
    _line++;
    _lineStart = _i;
  }

  void _skipSpace() {
    while (_i < src.length) {
      final c = src.codeUnitAt(_i);
      if (c == 0x0A) {
        _i++;
        _newline();
        _logical = _line;
        _bol = true;
        _space = true;
      } else if (c == 0x20 ||
          c == 0x09 ||
          c == 0x0D ||
          c == 0x0C ||
          c == 0x0B) {
        _i++;
        _space = true;
      } else if (c == 0x5C &&
          _i + 1 < src.length &&
          _isNewlineAfterBackslash()) {
        // A backslash at the end of a line joins it to the next.
        _i++;
        if (src.codeUnitAt(_i) == 0x0D) _i++;
        _i++;
        _newline();
        _space = true;
      } else if (c == 0x2F &&
          _i + 1 < src.length &&
          src.codeUnitAt(_i + 1) == 0x2F) {
        while (_i < src.length && src.codeUnitAt(_i) != 0x0A) {
          if (src.codeUnitAt(_i) == 0x5C && _isNewlineAfterBackslash()) {
            _i++;
            if (src.codeUnitAt(_i) == 0x0D) _i++;
            _i++;
            _newline();
            continue;
          }
          _i++;
        }
        _space = true;
      } else if (c == 0x2F &&
          _i + 1 < src.length &&
          src.codeUnitAt(_i + 1) == 0x2A) {
        final start = _loc;
        _i += 2;
        while (true) {
          if (_i + 1 >= src.length) {
            throw SketchError(
              SketchErrorKind.syntax,
              'This comment is never closed with */.',
              start,
            );
          }
          if (src.codeUnitAt(_i) == 0x2A && src.codeUnitAt(_i + 1) == 0x2F) {
            _i += 2;
            break;
          }
          if (src.codeUnitAt(_i) == 0x0A) {
            _i++;
            _newline();
          } else {
            _i++;
          }
        }
        _space = true;
      } else {
        return;
      }
    }
  }

  bool _isNewlineAfterBackslash() {
    var j = _i + 1;
    if (j < src.length && src.codeUnitAt(j) == 0x0D) j++;
    return j < src.length && src.codeUnitAt(j) == 0x0A;
  }

  Token _tok(TokKind kind, String text, SourceLoc loc, {int intValue = 0}) =>
      Token(
        kind,
        text,
        loc,
        logicalLine: _logical,
        startOfLine: _bol,
        spaceBefore: _space,
        intValue: intValue,
      );

  Token _next() {
    final loc = _loc;
    final c = src.codeUnitAt(_i);
    if (_isIdentStart(c)) {
      final s = _i;
      while (_i < src.length && _isIdentPart(src.codeUnitAt(_i))) {
        _i++;
      }
      final word = src.substring(s, _i);
      // String and character prefixes: u8"", L"", u'', and raw strings.
      if (_i < src.length &&
          (src.codeUnitAt(_i) == 0x22 || src.codeUnitAt(_i) == 0x27)) {
        if (word == 'L' || word == 'u8' || word == 'u' || word == 'U') {
          return src.codeUnitAt(_i) == 0x22 ? _string(loc) : _char(loc);
        }
        if ((word == 'R' || word == 'u8R' || word == 'LR') &&
            src.codeUnitAt(_i) == 0x22) {
          return _rawString(loc, s);
        }
      }
      return _tok(TokKind.ident, word, loc);
    }
    if (_isDigit(c) ||
        (c == 0x2E &&
            _i + 1 < src.length &&
            _isDigit(src.codeUnitAt(_i + 1)))) {
      return _number(loc);
    }
    if (c == 0x22) return _string(loc);
    if (c == 0x27) return _char(loc);
    for (final p in _puncts) {
      if (src.startsWith(p, _i)) {
        _i += p.length;
        return _tok(TokKind.punct, p, loc);
      }
    }
    throw SketchError(
      SketchErrorKind.syntax,
      'The character "${String.fromCharCode(c)}" does not belong in a sketch.',
      loc,
    );
  }

  Token _number(SourceLoc loc) {
    final s = _i;
    while (_i < src.length) {
      final c = src.codeUnitAt(_i);
      if (_isIdentPart(c) || c == 0x2E) {
        _i++;
      } else if (c == 0x27 &&
          _i + 1 < src.length &&
          _isIdentPart(src.codeUnitAt(_i + 1)) &&
          _i > s) {
        _i++; // C++14 digit separator
      } else if ((c == 0x2B || c == 0x2D) && _i > s) {
        final p = src.codeUnitAt(_i - 1) | 0x20;
        final hex =
            src.length > s + 1 && (src.codeUnitAt(s + 1) | 0x20) == 0x78;
        if ((p == 0x65 && !hex) || (p == 0x70 && hex)) {
          _i++;
        } else {
          break;
        }
      } else {
        break;
      }
    }
    final text = src.substring(s, _i);
    final clean = text.replaceAll("'", '');
    final lower = clean.toLowerCase();
    final isHex = lower.startsWith('0x');
    final isFloat =
        !isHex && (lower.contains('.') || lower.contains('e')) ||
        isHex && lower.contains('p');
    if (isFloat) {
      var body = lower;
      var fSuffix = false;
      if (body.endsWith('f')) {
        fSuffix = true;
        body = body.substring(0, body.length - 1);
      } else if (body.endsWith('l')) {
        body = body.substring(0, body.length - 1);
      }
      final v = isHex ? _hexFloat(body) : double.tryParse(body);
      if (v == null) {
        throw SketchError(
          SketchErrorKind.syntax,
          'The number "$text" is not written correctly.',
          loc,
        );
      }
      return Token(
        TokKind.floatLit,
        text,
        loc,
        logicalLine: _logical,
        startOfLine: _bol,
        spaceBefore: _space,
        floatValue: v,
        floatSuffix: fSuffix,
      );
    }
    var body = lower;
    var unsignedSuffix = false;
    var longs = 0;
    while (body.isNotEmpty) {
      final last = body[body.length - 1];
      if (last == 'u') {
        unsignedSuffix = true;
      } else if (last == 'l') {
        longs++;
      } else {
        break;
      }
      body = body.substring(0, body.length - 1);
    }
    var radix = 10;
    var digits = body;
    if (body.startsWith('0x')) {
      radix = 16;
      digits = body.substring(2);
    } else if (body.startsWith('0b')) {
      radix = 2;
      digits = body.substring(2);
    } else if (body.length > 1 && body.startsWith('0')) {
      radix = 8;
      digits = body.substring(1);
    }
    final big = digits.isEmpty ? null : BigInt.tryParse(digits, radix: radix);
    if (big == null) {
      throw SketchError(
        SketchErrorKind.syntax,
        'The number "$text" is not written correctly.',
        loc,
      );
    }
    if (big.bitLength > 64) {
      throw SketchError(
        SketchErrorKind.type,
        'The number $text is too large for any integer type.',
        loc,
      );
    }
    return Token(
      TokKind.intLit,
      text,
      loc,
      logicalLine: _logical,
      startOfLine: _bol,
      spaceBefore: _space,
      intValue: big.toSigned(64).toInt(),
      unsignedSuffix: unsignedSuffix,
      longCount: longs,
      radix: radix,
    );
  }

  /// A hex float such as `0x1.8p3`: hex digits, a point, and a power of
  /// two. Null when it is not one.
  static double? _hexFloat(String body) {
    final m = RegExp(r'^0x([0-9a-f]*)(?:\.([0-9a-f]*))?p([+-]?\d+)$')
        .firstMatch(body);
    if (m == null) return null;
    final whole = m[1]!, frac = m[2] ?? '';
    if (whole.isEmpty && frac.isEmpty) return null;
    final mant = BigInt.parse('0$whole$frac', radix: 16);
    final exp = int.parse(m[3]!) - 4 * frac.length;
    return mant.toDouble() * math.pow(2, exp);
  }

  int _escape(SourceLoc loc) {
    // At the character after the backslash.
    final c = src.codeUnitAt(_i);
    _i++;
    switch (c) {
      case 0x6E:
        return 10;
      case 0x74:
        return 9;
      case 0x72:
        return 13;
      case 0x30:
      case 0x31:
      case 0x32:
      case 0x33:
      case 0x34:
      case 0x35:
      case 0x36:
      case 0x37:
        var v = c - 0x30;
        var n = 1;
        while (n < 3 && _i < src.length) {
          final d = src.codeUnitAt(_i);
          if (d < 0x30 || d > 0x37) break;
          v = v * 8 + d - 0x30;
          _i++;
          n++;
        }
        return v & 0xFF;
      case 0x78:
        var v = 0;
        var n = 0;
        while (_i < src.length) {
          final d = src.codeUnitAt(_i);
          final h = _hexVal(d);
          if (h < 0) break;
          v = v * 16 + h;
          _i++;
          n++;
        }
        if (n == 0) {
          throw SketchError(
            SketchErrorKind.syntax,
            r'"\x" needs hex digits after it.',
            loc,
          );
        }
        return v & 0xFF;
      case 0x61:
        return 7;
      case 0x62:
        return 8;
      case 0x66:
        return 12;
      case 0x76:
        return 11;
      case 0x5C:
        return 0x5C;
      case 0x27:
        return 0x27;
      case 0x22:
        return 0x22;
      case 0x3F:
        return 0x3F;
      case 0x65:
        return 27;
      default:
        throw SketchError(
          SketchErrorKind.syntax,
          'Unknown escape "\\${String.fromCharCode(c)}".',
          loc,
        );
    }
  }

  Token _string(SourceLoc loc) {
    final s = _i;
    _i++; // opening quote
    final bytes = <int>[];
    while (true) {
      if (_i >= src.length || src.codeUnitAt(_i) == 0x0A) {
        throw SketchError(
          SketchErrorKind.syntax,
          'This text is missing its closing quote (").',
          loc,
        );
      }
      final c = src.codeUnitAt(_i);
      if (c == 0x22) {
        _i++;
        break;
      }
      if (c == 0x5C) {
        if (_isNewlineAfterBackslash()) {
          _i++;
          if (src.codeUnitAt(_i) == 0x0D) _i++;
          _i++;
          _newline();
          continue;
        }
        _i++;
        bytes.add(_escape(loc));
        continue;
      }
      if (c < 0x80) {
        bytes.add(c);
        _i++;
      } else {
        // Keep non-ASCII text as its UTF-8 bytes, the way the compiler does.
        final end = _i + (c >= 0xD800 && c <= 0xDBFF ? 2 : 1);
        bytes.addAll(utf8.encode(src.substring(_i, end)));
        _i = end;
      }
    }
    return Token(
      TokKind.stringLit,
      src.substring(s, _i),
      loc,
      logicalLine: _logical,
      startOfLine: _bol,
      spaceBefore: _space,
      bytes: bytes,
    );
  }

  /// R"delim(text)delim", which may span lines and has no escapes.
  Token _rawString(SourceLoc loc, int start) {
    final open = src.indexOf('(', _i + 1);
    if (open < 0 || open - _i - 1 > 16) {
      throw SketchError(
        SketchErrorKind.syntax,
        'This raw string needs R"( and )".',
        loc,
      );
    }
    final delim = src.substring(_i + 1, open);
    final close = src.indexOf(')$delim"', open + 1);
    if (close < 0) {
      throw SketchError(
        SketchErrorKind.syntax,
        'This raw string is never closed.',
        loc,
      );
    }
    final text = src.substring(open + 1, close);
    final end = close + delim.length + 2;
    for (var k = _i; k < end; k++) {
      if (src.codeUnitAt(k) == 0x0A) {
        _line++;
        _lineStart = k + 1;
      }
    }
    _i = end;
    return Token(
      TokKind.stringLit,
      src.substring(start, end),
      loc,
      logicalLine: _logical,
      startOfLine: _bol,
      spaceBefore: _space,
      bytes: utf8.encode(text),
    );
  }

  Token _char(SourceLoc loc) {
    final s = _i;
    _i++;
    final values = <int>[];
    while (true) {
      if (_i >= src.length || src.codeUnitAt(_i) == 0x0A) {
        throw SketchError(
          SketchErrorKind.syntax,
          "This character is missing its closing quote (').",
          loc,
        );
      }
      final c = src.codeUnitAt(_i);
      if (c == 0x27) {
        _i++;
        break;
      }
      if (c == 0x5C) {
        _i++;
        values.add(_escape(loc));
      } else if (c < 0x80) {
        values.add(c);
        _i++;
      } else {
        throw SketchError(
          SketchErrorKind.syntax,
          'A character in single quotes must be a plain ASCII character.',
          loc,
        );
      }
    }
    if (values.isEmpty) {
      throw SketchError(
        SketchErrorKind.syntax,
        "Empty character constant ''.",
        loc,
      );
    }
    var v = 0;
    for (final b in values) {
      v = (v << 8) | b;
    }
    return Token(
      TokKind.charLit,
      src.substring(s, _i),
      loc,
      logicalLine: _logical,
      startOfLine: _bol,
      spaceBefore: _space,
      intValue: v,
      longCount: values.length,
    );
  }
}

int _hexVal(int d) {
  if (d >= 0x30 && d <= 0x39) return d - 0x30;
  if (d >= 0x61 && d <= 0x66) return d - 0x61 + 10;
  if (d >= 0x41 && d <= 0x46) return d - 0x41 + 10;
  return -1;
}

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
bool _isIdentStart(int c) =>
    (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A) || c == 0x5F;
bool _isIdentPart(int c) => _isIdentStart(c) || _isDigit(c);
