import 'dart:math' as math;
import 'dart:typed_data';

import 'board.dart';
import 'compiler.dart';
import 'errors.dart';
import 'natives.dart';
import 'print.dart';
import 'runtime.dart';
import 'types.dart';

// The core String class, the C string functions and printf.

LValue _selfPlace(CallCtx c) {
  final lv = c.self?.lv;
  if (lv == null) {
    c.error('${c.name} changes the String, so it needs a String variable.');
  }
  return lv;
}

Ev _selfText(CallCtx c) => c.selfEv;

NativeFn _sfn(Bound Function(CallCtx c) bind) => NativeFn(bind);

int _parseLong(String s) {
  final m = RegExp(r'^\s*([+-]?\d+)').firstMatch(s);
  if (m == null) return 0;
  return (BigInt.tryParse(m.group(1)!) ?? BigInt.zero).toSigned(32).toInt();
}

double _parseDouble(String s) {
  final m = RegExp(
    r'^\s*([+-]?(\d+\.?\d*([eE][+-]?\d+)?|\.\d+([eE][+-]?\d+)?))',
  ).firstMatch(s);
  if (m == null) return 0;
  return double.tryParse(m.group(1)!) ?? 0;
}

/// Mutating helper: replaces the String in its variable.
Bound _mutate(CallCtx c, String Function(String old, Slots s) f) {
  final lv = _selfPlace(c);
  return voidCall(c, (s) => lv.set(s, f(lv.get(s) as String, s)));
}

final Map<String, NativeFn> _stringMethods = {
  'length': _sfn((c) {
    c.need(0);
    final g = _selfText(c);
    return Bound(c.t.uint, (s) => (g(s) as String).length);
  }),
  'isEmpty': _sfn((c) {
    final g = _selfText(c);
    return Bound(c.t.bool_, (s) => (g(s) as String).isEmpty ? 1 : 0);
  }),
  'charAt': _sfn((c) {
    c.need(1);
    final g = _selfText(c);
    final i = c.uint(0);
    final ch = c.t.char;
    return Bound(ch, (s) {
      final str = g(s) as String;
      final k = i(s) as int;
      return k < str.length ? ch.wrap(str.codeUnitAt(k)) : 0;
    });
  }),
  'setCharAt': _sfn((c) {
    c.need(2);
    final i = c.uint(0);
    final v = c.u8(1);
    return _mutate(c, (old, s) {
      final k = i(s) as int;
      if (k >= old.length) return old;
      return old.replaceRange(k, k + 1, String.fromCharCode(v(s) as int));
    });
  }),
  'substring': _sfn((c) {
    c.need(1, 2);
    final g = _selfText(c);
    final a = c.uint(0);
    final b = c.n > 1 ? c.uint(1) : null;
    return Bound(c.t.string, (s) {
      final str = g(s) as String;
      var left = a(s) as int;
      var right = b == null ? str.length : b(s) as int;
      if (left > right) {
        final tmp = left;
        left = right;
        right = tmp;
      }
      if (left >= str.length) return '';
      if (right > str.length) right = str.length;
      return str.substring(left, right);
    });
  }),
  'indexOf': _sfn((c) => _indexOf(c, last: false)),
  'lastIndexOf': _sfn((c) => _indexOf(c, last: true)),
  'startsWith': _sfn((c) {
    c.need(1, 2);
    final g = _selfText(c);
    final p = c.text(0);
    final off = c.intOr(1, 0, c.t.uint);
    return Bound(c.t.bool_, (s) {
      final str = g(s) as String;
      final o = off(s) as int;
      return o <= str.length && str.startsWith(p(s) as String, o) ? 1 : 0;
    });
  }),
  'endsWith': _sfn((c) {
    final g = _selfText(c);
    final p = c.text(0);
    return Bound(
      c.t.bool_,
      (s) => (g(s) as String).endsWith(p(s) as String) ? 1 : 0,
    );
  }),
  'equals': _sfn((c) {
    final g = _selfText(c);
    final p = c.text(0);
    return Bound(c.t.bool_, (s) => g(s) == p(s) ? 1 : 0);
  }),
  'equalsIgnoreCase': _sfn((c) {
    final g = _selfText(c);
    final p = c.text(0);
    return Bound(
      c.t.bool_,
      (s) => (g(s) as String).toLowerCase() == (p(s) as String).toLowerCase()
          ? 1
          : 0,
    );
  }),
  'compareTo': _sfn((c) {
    final g = _selfText(c);
    final p = c.text(0);
    return Bound(c.t.int_, (s) => _strcmp(g(s) as String, p(s) as String));
  }),
  'toInt': _sfn((c) {
    final g = _selfText(c);
    return Bound(c.t.long, (s) => _parseLong(g(s) as String));
  }),
  'toFloat': _sfn((c) {
    final g = _selfText(c);
    return Bound(c.t.float_, (s) => toF32(_parseDouble(g(s) as String)));
  }),
  'toDouble': _sfn((c) {
    final g = _selfText(c);
    final d = c.t.double_;
    return Bound(d, (s) => d.round(_parseDouble(g(s) as String)));
  }),
  'toUpperCase': _sfn((c) => _mutate(c, (old, s) => _ascii(old, upper: true))),
  'toLowerCase': _sfn((c) => _mutate(c, (old, s) => _ascii(old, upper: false))),
  'trim': _sfn((c) => _mutate(c, (old, s) => _trimC(old))),
  'replace': _sfn((c) {
    c.need(2);
    final a = c.text(0);
    final b = c.text(1);
    return _mutate(c, (old, s) {
      final find = a(s) as String;
      if (find.isEmpty) return old;
      return old.replaceAll(find, b(s) as String);
    });
  }),
  'remove': _sfn((c) {
    c.need(1, 2);
    final i = c.uint(0);
    final n = c.n > 1 ? c.uint(1) : null;
    return _mutate(c, (old, s) {
      final k = i(s) as int;
      if (k >= old.length) return old;
      var cnt = n == null ? old.length - k : n(s) as int;
      if (k + cnt > old.length) cnt = old.length - k;
      return old.replaceRange(k, k + cnt, '');
    });
  }),
  'reserve': _sfn((c) => Bound(c.t.bool_, (_) => 1)),
  'concat': _sfn((c) {
    c.need(1);
    final add = c.compiler.stringFrom(c.args[0], c.loc);
    final lv = _selfPlace(c);
    return Bound(c.t.bool_, (s) {
      lv.set(s, (lv.get(s) as String) + (add(s) as String));
      return 1;
    });
  }),
  'c_str': _sfn((c) {
    final g = _selfText(c);
    final ch = c.t.char;
    return Bound(
      PointerType(ch),
      (s) => Ptr(cStringList(g(s) as String, ch), 0),
    );
  }),
  'toCharArray': _sfn((c) => _copyOut(c)),
  'getBytes': _sfn((c) => _copyOut(c)),
};

Bound _copyOut(CallCtx c) {
  c.need(2, 3);
  final g = _selfText(c);
  final buf = c.raw(0);
  final len = c.uint(1);
  final ch = c.t.char;
  final loc = c.loc;
  return voidCall(c, (s) {
    final p = buf(s) as Ptr?;
    if (p == null) throw RuntimeFault('toCharArray got a NULL buffer.', loc);
    final n = len(s) as int;
    if (n == 0) return;
    final str = g(s) as String;
    final take = str.length < n - 1 ? str.length : n - 1;
    writeCString(p, str.substring(0, take), ch, loc);
  });
}

Bound _indexOf(CallCtx c, {required bool last}) {
  c.need(1, 2);
  final g = _selfText(c);
  final p = c.text(0);
  final from = c.n > 1 ? c.uint(1) : null;
  final isChar = c.type(0) is IntType;
  return Bound(c.t.int_, (s) {
    final str = g(s) as String;
    final needle = p(s) as String;
    if (last) {
      // The core's String::lastIndexOf: -1 for empty text or needle, and
      // for a char looked for from past the end.
      if (str.isEmpty || needle.isEmpty || needle.length > str.length) {
        return -1;
      }
      var f = from == null ? str.length - 1 : (from(s) as int);
      if (f >= str.length) {
        if (isChar && from != null) return -1;
        f = str.length - 1;
      }
      return str.lastIndexOf(needle, f);
    }
    final f = from == null ? 0 : from(s) as int;
    if (f >= str.length) return -1;
    return str.indexOf(needle, f);
  });
}

String _ascii(String s, {required bool upper}) {
  final out = StringBuffer();
  for (final ch in s.codeUnits) {
    if (upper && ch >= 0x61 && ch <= 0x7A) {
      out.writeCharCode(ch - 32);
    } else if (!upper && ch >= 0x41 && ch <= 0x5A) {
      out.writeCharCode(ch + 32);
    } else {
      out.writeCharCode(ch);
    }
  }
  return out.toString();
}

String _trimC(String s) {
  bool sp(int ch) => ch == 0x20 || (ch >= 9 && ch <= 13);
  var a = 0;
  var b = s.length;
  while (a < b && sp(s.codeUnitAt(a))) {
    a++;
  }
  while (b > a && sp(s.codeUnitAt(b - 1))) {
    b--;
  }
  return s.substring(a, b);
}

int _strcmp(String a, String b) {
  final n = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    final d = a.codeUnitAt(i) - b.codeUnitAt(i);
    if (d != 0) return d;
  }
  if (a.length == b.length) return 0;
  return a.length < b.length ? -b.codeUnitAt(n) : a.codeUnitAt(n);
}

Map<String, NativeFn> stringMethodsOf(Compiler c) => _stringMethods;

final _stringCtor = NativeFn((c) {
  c.need(0, 2);
  if (c.n == 0) return Bound(c.t.string, (_) => '');
  final ty = c.args[0].type;
  if (c.n == 1) {
    return Bound(c.t.string, c.compiler.stringFrom(c.args[0], c.loc));
  }
  final v = c.raw(0);
  final x = c.int_(1);
  if (ty is FloatType) {
    final board = c.board;
    return Bound(c.t.string, (s) {
      final places = x(s) as int;
      return dtostrf(v(s) as double, places + 2, places, board);
    });
  }
  if (ty is IntType) {
    final it = ty.bits < c.t.int_.bits && ty.signed ? c.t.int_ : ty;
    final board = c.board;
    return Bound(
      c.t.string,
      (s) => integerToText(v(s) as int, it, x(s) as int, board),
    );
  }
  c.error('String(value, base) needs a number.');
});

NativeFn stringConstructorOf(Compiler c) => _stringCtor;

// ------------------------------------------------------------ C strings

Ptr _p(Object? v, SourceLoc loc) {
  if (v == null) throw RuntimeFault('A text function got a NULL pointer.', loc);
  return v as Ptr;
}

int _elemSize(CallCtx c, int i) {
  var ty = c.args[i].type;
  if (ty is ArrayType) return ty.elem.size(c.board);
  if (ty is PointerType) {
    final t = ty.target;
    return t is VoidType ? 1 : t.size(c.board);
  }
  return 1;
}

NativeFn _cf(Bound Function(CallCtx c) bind) => NativeFn(bind);

Bound _strcpyLike(CallCtx c, {required bool append, bool limited = false}) {
  c.need(limited ? 3 : 2);
  final d = c.raw(0);
  final src = c.text(1);
  final n = limited ? c.ulong(2) : null;
  final ch = c.t.char;
  final loc = c.loc;
  return Bound(PointerType(ch), (s) {
    final dst = _p(d(s), loc);
    var text = src(s) as String;
    if (n != null) {
      final lim = n(s) as int;
      if (text.length > lim) text = text.substring(0, lim);
      if (!append) {
        // strncpy pads with zeros and adds no zero when the text fills it.
        for (var k = 0; k < lim; k++) {
          final at = dst.index + k;
          if (at >= dst.base.length) {
            throw RuntimeFault(
              'strncpy writes past the end of its array.',
              loc,
            );
          }
          dst.base[at] = k < text.length ? ch.wrap(text.codeUnitAt(k)) : 0;
        }
        return dst;
      }
    }
    if (append) {
      final cur = readCString(dst, loc);
      writeCString(dst.plus(cur.length), text, ch, loc);
    } else {
      writeCString(dst, text, ch, loc);
    }
    return dst;
  });
}

Bound _toText(CallCtx c, String Function(int v, int base) f, IntType ty) {
  c.need(3);
  final v = c.arg(0, ty);
  final d = c.raw(1);
  final base = c.int_(2);
  final ch = c.t.char;
  final loc = c.loc;
  return Bound(PointerType(ch), (s) {
    final p = _p(d(s), loc);
    writeCString(p, f(v(s) as int, base(s) as int), ch, loc);
    return p;
  });
}

final Map<String, NativeFn> cTextFunctions = {
  'strlen': _cf((c) {
    c.need(1);
    final t = c.text(0);
    return Bound(c.t.sizeT, (s) => (t(s) as String).length);
  }),
  'strcpy': _cf((c) => _strcpyLike(c, append: false)),
  'strncpy': _cf((c) => _strcpyLike(c, append: false, limited: true)),
  'strcat': _cf((c) => _strcpyLike(c, append: true)),
  'strncat': _cf((c) => _strcpyLike(c, append: true, limited: true)),
  'strcmp': _cf((c) {
    c.need(2);
    final a = c.text(0), b = c.text(1);
    return Bound(c.t.int_, (s) => _strcmp(a(s) as String, b(s) as String));
  }),
  'strncmp': _cf((c) {
    c.need(3);
    final a = c.text(0), b = c.text(1);
    final n = c.ulong(2);
    return Bound(c.t.int_, (s) {
      final k = n(s) as int;
      var x = a(s) as String, y = b(s) as String;
      if (x.length > k) x = x.substring(0, k);
      if (y.length > k) y = y.substring(0, k);
      return _strcmp(x, y);
    });
  }),
  'strcasecmp': _cf((c) {
    final a = c.text(0), b = c.text(1);
    return Bound(
      c.t.int_,
      (s) => _strcmp(
        (a(s) as String).toLowerCase(),
        (b(s) as String).toLowerCase(),
      ),
    );
  }),
  'strchr': _cf((c) => _strchr(c, last: false)),
  'strrchr': _cf((c) => _strchr(c, last: true)),
  'strstr': _cf((c) {
    c.need(2);
    final p = c.raw(0);
    final hay = c.text(0), needle = c.text(1);
    final loc = c.loc;
    return Bound(PointerType(c.t.char), (s) {
      final i = (hay(s) as String).indexOf(needle(s) as String);
      return i < 0 ? null : _p(p(s), loc).plus(i);
    });
  }),
  'memset': _cf((c) {
    c.need(3);
    final p = c.raw(0);
    final v = c.int_(1);
    final n = c.ulong(2);
    final size = _elemSize(c, 0);
    final loc = c.loc;
    final t0 = c.args[0].type;
    final elem = t0 is PointerType
        ? t0.target
        : (t0 is ArrayType ? t0.elem : null);
    return Bound(PointerType(c.t.void_), (s) {
      final dst = _p(p(s), loc);
      final byte = (v(s) as int) & 0xFF;
      final cells = (n(s) as int) ~/ size;
      Object? fill;
      if (elem is IntType) {
        var x = 0;
        for (var k = 0; k < size; k++) {
          x = (x << 8) | byte;
        }
        fill = elem.wrap(x);
      } else if (elem is FloatType) {
        if (byte != 0) {
          throw unsupported(
            'memset of a float array to a value other than 0',
            loc,
          );
        }
        fill = 0.0;
      } else if (byte == 0 && elem is! StructType) {
        fill = 0;
      } else {
        throw unsupported('memset of a ${elem?.name ?? 'value'}', loc);
      }
      for (var k = 0; k < cells; k++) {
        dst.plus(k).write(fill, loc);
      }
      return dst;
    });
  }),
  'memcpy': _cf((c) => _memcpy(c)),
  'memmove': _cf((c) => _memcpy(c)),
  'memcpy_P': _cf((c) => _memcpy(c)),
  'memcmp': _cf((c) {
    c.need(3);
    final a = c.raw(0), b = c.raw(1);
    final n = c.ulong(2);
    final size = _elemSize(c, 0);
    final loc = c.loc;
    return Bound(c.t.int_, (s) {
      final x = _p(a(s), loc), y = _p(b(s), loc);
      final cells = (n(s) as int) ~/ size;
      for (var k = 0; k < cells; k++) {
        final u = x.plus(k).read(loc), v = y.plus(k).read(loc);
        if (u != v) return (u is num && v is num) ? (u < v ? -1 : 1) : 1;
      }
      return 0;
    });
  }),
  'atoi': _cf((c) {
    final t = c.text(0);
    final ty = c.t.int_;
    return Bound(ty, (s) => ty.wrap(_parseLong(t(s) as String)));
  }),
  'atol': _cf((c) {
    final t = c.text(0);
    return Bound(c.t.long, (s) => _parseLong(t(s) as String));
  }),
  'atof': _cf((c) {
    final t = c.text(0);
    final d = c.t.double_;
    return Bound(d, (s) => d.round(_parseDouble(t(s) as String)));
  }),
  'strtol': _cf((c) => _strtol(c, c.t.long)),
  'strtoul': _cf((c) => _strtol(c, c.t.ulong)),
  'strtod': _cf((c) {
    final t = c.text(0);
    final d = c.t.double_;
    return Bound(d, (s) => d.round(_parseDouble(t(s) as String)));
  }),
  'itoa': _cf(
    (c) =>
        _toText(c, (v, b) => integerToText(v, c.t.int_, b, c.board), c.t.int_),
  ),
  'ltoa': _cf(
    (c) =>
        _toText(c, (v, b) => integerToText(v, c.t.long, b, c.board), c.t.long),
  ),
  'utoa': _cf(
    (c) =>
        _toText(c, (v, b) => integerToText(v, c.t.uint, b, c.board), c.t.uint),
  ),
  'ultoa': _cf(
    (c) => _toText(
      c,
      (v, b) => integerToText(v, c.t.ulong, b, c.board),
      c.t.ulong,
    ),
  ),
  'dtostrf': _cf((c) {
    c.need(4);
    final v = c.dbl(0);
    final w = c.arg(1, c.t.schar);
    final p = c.u8(2);
    final d = c.raw(3);
    final ch = c.t.char;
    final board = c.board;
    final loc = c.loc;
    return Bound(PointerType(ch), (s) {
      final ptr = _p(d(s), loc);
      writeCString(
        ptr,
        dtostrf(v(s) as double, w(s) as int, p(s) as int, board),
        ch,
        loc,
      );
      return ptr;
    });
  }),
  'sprintf': _cf((c) => _sprintf(c, limited: false)),
  'sprintf_P': _cf((c) => _sprintf(c, limited: false)),
  'snprintf': _cf((c) => _sprintf(c, limited: true)),
  'snprintf_P': _cf((c) => _sprintf(c, limited: true)),
  'strcpy_P': _cf((c) => _strcpyLike(c, append: false)),
  'strncpy_P': _cf((c) => _strcpyLike(c, append: false, limited: true)),
  'strcat_P': _cf((c) => _strcpyLike(c, append: true)),
  'strlen_P': _cf((c) {
    final t = c.text(0);
    return Bound(c.t.sizeT, (s) => (t(s) as String).length);
  }),
  'strcmp_P': _cf((c) {
    final a = c.text(0), b = c.text(1);
    return Bound(c.t.int_, (s) => _strcmp(a(s) as String, b(s) as String));
  }),
};

Bound _strchr(CallCtx c, {required bool last}) {
  c.need(2);
  final p = c.raw(0);
  final t = c.text(0);
  final v = c.int_(1);
  final loc = c.loc;
  return Bound(PointerType(c.t.char), (s) {
    final str = t(s) as String;
    final ch = (v(s) as int) & 0xFF;
    if (ch == 0) return _p(p(s), loc).plus(str.length);
    final ch1 = String.fromCharCode(ch);
    final i = last ? str.lastIndexOf(ch1) : str.indexOf(ch1);
    return i < 0 ? null : _p(p(s), loc).plus(i);
  });
}

Bound _strtol(CallCtx c, IntType ty) {
  c.need(3);
  final t = c.text(0);
  final raw = c.raw(0);
  final end = c.raw(1);
  final base = c.int_(2);
  final loc = c.loc;
  return Bound(ty, (s) {
    final whole = t(s) as String;
    final str = whole.trimLeft();
    var used = whole.length - str.length;
    var b = base(s) as int;
    var body = str;
    var neg = false;
    if (body.startsWith('-') || body.startsWith('+')) {
      neg = body.startsWith('-');
      body = body.substring(1);
      used++;
    }
    if ((b == 0 || b == 16) &&
        (body.startsWith('0x') || body.startsWith('0X'))) {
      b = 16;
      body = body.substring(2);
      used += 2;
    } else if (b == 0) {
      b = body.startsWith('0') ? 8 : 10;
    }
    // The limit the value saturates at, as C's strtol and strtoul do.
    final max = ty.signed
        ? (neg ? 1 << (ty.bits - 1) : (1 << (ty.bits - 1)) - 1)
        : (1 << ty.bits) - 1;
    var v = 0;
    var digits = 0;
    var over = false;
    for (final cu in body.codeUnits) {
      final d = cu >= 0x30 && cu <= 0x39
          ? cu - 0x30
          : (cu | 0x20) >= 0x61 && (cu | 0x20) <= 0x7A
          ? (cu | 0x20) - 0x61 + 10
          : 99;
      if (d >= b) break;
      digits++;
      if (!over) {
        v = v * b + d;
        if (v > max) over = true;
      }
    }
    // The end pointer is the first character not read, or the start when
    // there were no digits.
    final e = end(s);
    final from = raw(s);
    if (e is Ptr && from is Ptr) {
      e.write(digits == 0 ? from : from.plus(used + digits), loc);
    }
    if (over) return ty.signed ? (neg ? -max : max) : max;
    return ty.wrap(neg ? -v : v);
  });
}

Bound _memcpy(CallCtx c) {
  c.need(3);
  final d = c.raw(0), src = c.raw(1);
  final n = c.ulong(2);
  final size = _elemSize(c, 0);
  final loc = c.loc;
  final t0 = c.args[0].type;
  final copier = c.compiler.copierFor(
    t0 is PointerType ? t0.target : (t0 is ArrayType ? t0.elem : c.t.uchar),
  );
  return Bound(PointerType(c.t.void_), (s) {
    final dst = _p(d(s), loc), from = _p(src(s), loc);
    final cells = (n(s) as int) ~/ size;
    final tmp = [for (var k = 0; k < cells; k++) from.plus(k).read(loc)];
    for (var k = 0; k < cells; k++) {
      dst.plus(k).write(copier == null ? tmp[k] : copier(tmp[k]), loc);
    }
    return dst;
  });
}

Bound _sprintf(CallCtx c, {required bool limited}) {
  final first = limited ? 2 : 1;
  if (c.n < first + 1) c.need(first + 1, 99);
  final d = c.raw(0);
  final lim = limited ? c.ulong(1) : null;
  final f = formatter(c, first);
  final ch = c.t.char;
  final loc = c.loc;
  return Bound(c.t.int_, (s) {
    final p = _p(d(s), loc);
    final text = f(s) as String;
    if (lim != null) {
      final n = lim(s) as int;
      if (n == 0) return text.length;
      writeCString(
        p,
        text.length > n - 1 ? text.substring(0, n - 1) : text,
        ch,
        loc,
      );
    } else {
      writeCString(p, text, ch, loc);
    }
    return text.length;
  });
}

/// The C printf format at argument [fi] with the arguments after it.
Ev formatter(CallCtx c, int fi) {
  if (!c.isText(fi)) c.error('The format of ${c.name} must be text.');
  final fmt = c.text(fi);
  final evs = <Ev>[];
  final types = <CType>[];
  for (var i = fi + 1; i < c.n; i++) {
    final ty = c.args[i].type;
    types.add(ty is ArrayType ? ty.decayed : ty);
    evs.add(c.raw(i));
  }
  final board = c.board;
  final loc = c.loc;
  return (s) {
    final vals = [for (final e in evs) e(s)];
    return formatC(fmt(s) as String, vals, types, board, loc);
  };
}

/// C printf formatting with the board's integer widths. AVR boards print
/// `?` for %f, the way their default printf does.
String formatC(
  String fmt,
  List<Object?> vals,
  List<CType> types,
  Board board,
  SourceLoc loc,
) {
  final out = StringBuffer();
  var ai = 0;
  Object? next() {
    if (ai >= vals.length) {
      throw RuntimeFault(
        'The format "$fmt" needs more values than were given.',
        loc,
      );
    }
    return vals[ai++];
  }

  CType? nextType() => ai < types.length ? types[ai] : null;
  var i = 0;
  while (i < fmt.length) {
    final ch = fmt[i];
    if (ch != '%') {
      out.write(ch);
      i++;
      continue;
    }
    i++;
    if (i >= fmt.length) break;
    var left = false, zero = false, plus = false, space = false, alt = false;
    while (i < fmt.length && '-0+ #'.contains(fmt[i])) {
      switch (fmt[i]) {
        case '-':
          left = true;
        case '0':
          zero = true;
        case '+':
          plus = true;
        case ' ':
          space = true;
        default:
          alt = true;
      }
      i++;
    }
    var width = 0;
    if (i < fmt.length && fmt[i] == '*') {
      width = (next() as num).toInt();
      if (width < 0) {
        left = true;
        width = -width;
      }
      i++;
    } else {
      while (i < fmt.length &&
          fmt.codeUnitAt(i) >= 0x30 &&
          fmt.codeUnitAt(i) <= 0x39) {
        width = width * 10 + fmt.codeUnitAt(i) - 0x30;
        i++;
      }
    }
    int? prec;
    if (i < fmt.length && fmt[i] == '.') {
      i++;
      prec = 0;
      if (i < fmt.length && fmt[i] == '*') {
        prec = (next() as num).toInt();
        i++;
      } else {
        while (i < fmt.length &&
            fmt.codeUnitAt(i) >= 0x30 &&
            fmt.codeUnitAt(i) <= 0x39) {
          prec = prec! * 10 + fmt.codeUnitAt(i) - 0x30;
          i++;
        }
      }
    }
    var bits = board.intBits;
    while (i < fmt.length && 'hlLqjzt'.contains(fmt[i])) {
      switch (fmt[i]) {
        case 'h':
          bits = fmt[i - 1] == 'h' ? 8 : 16;
        case 'l':
          bits = fmt[i - 1] == 'l' ? 64 : 32;
        case 'L' || 'q' || 'j':
          bits = 64;
        default:
          bits = board.intBits;
      }
      i++;
    }
    if (i >= fmt.length) break;
    final conv = fmt[i];
    i++;
    String body;
    var sign = '';
    var numeric = false;
    switch (conv) {
      case '%':
        out.write('%');
        continue;
      case 'd' || 'i':
        numeric = true;
        var v = _asInt(next());
        v = bits == 64 ? v : v.toSigned(bits);
        if (v < 0) {
          sign = '-';
          body = BigInt.from(v).abs().toString();
        } else {
          sign = plus ? '+' : (space ? ' ' : '');
          body = '$v';
        }
        if (prec != null) body = body.padLeft(prec, '0');
      case 'u' || 'x' || 'X' || 'o':
        numeric = true;
        final v = _asInt(next());
        final big = BigInt.from(v).toUnsigned(bits);
        final radix = conv == 'u' ? 10 : (conv == 'o' ? 8 : 16);
        body = big.toRadixString(radix);
        if (conv == 'X') body = body.toUpperCase();
        if (prec != null) body = body.padLeft(prec, '0');
        if (alt && big != BigInt.zero) {
          if (conv == 'x') sign = '0x';
          if (conv == 'X') sign = '0X';
          if (conv == 'o') body = '0$body';
        }
      case 'c':
        body = String.fromCharCode(_asInt(next()) & 0xFF);
      case 's':
        final ty = nextType();
        final v = next();
        if (ty is IntType || (v is! String && v is! Ptr && v != null)) {
          throw RuntimeFault('%s was given a number, not text.', loc);
        }
        body = v is String ? v : readCString(v, loc);
        if (prec != null && body.length > prec) body = body.substring(0, prec);
      case 'f' || 'F' || 'e' || 'E' || 'g' || 'G':
        final v = next();
        if (board.isAvr) {
          body = '?';
          break;
        }
        numeric = true;
        var d = v is double ? v : (v as num).toDouble();
        if (d < 0 || (d == 0 && d.isNegative)) {
          sign = '-';
          d = -d;
        } else {
          sign = plus ? '+' : (space ? ' ' : '');
        }
        body = _formatFloat(d, conv, prec ?? 6, alt);
      case 'p':
        next();
        body = '0x0';
      default:
        throw unsupported('The printf conversion %$conv', loc);
    }
    final total = sign.length + body.length;
    if (total >= width) {
      out.write(sign);
      out.write(body);
    } else if (left) {
      out.write(sign);
      out.write(body);
      out.write(' ' * (width - total));
    } else if (zero &&
        numeric &&
        (prec == null || 'feg'.contains(conv.toLowerCase()))) {
      out.write(sign);
      out.write('0' * (width - total));
      out.write(body);
    } else {
      out.write(' ' * (width - total));
      out.write(sign);
      out.write(body);
    }
  }
  return out.toString();
}

int _asInt(Object? v) {
  if (v is int) return v;
  if (v is double) return v.truncate();
  if (v == null) return 0;
  throw RuntimeFault(
    'A printf number was given something that is not a number.',
  );
}

String _formatFloat(double d, String conv, int prec, bool alt) {
  if (d.isNaN) return conv == conv.toUpperCase() ? 'NAN' : 'nan';
  if (d.isInfinite) return conv == conv.toUpperCase() ? 'INF' : 'inf';
  switch (conv) {
    case 'f' || 'F':
      return _fixed(d, prec);
    case 'e' || 'E':
      final s = _exp(d, prec);
      return conv == 'E' ? s.toUpperCase() : s;
    default:
      final p = prec == 0 ? 1 : prec;
      final x = d == 0 ? 0 : int.parse(_exp(d, p - 1).split('e')[1]);
      String s;
      if (p > x && x >= -4) {
        s = _fixed(d, p - 1 - x);
      } else {
        s = _exp(d, p - 1);
      }
      if (!alt) {
        final ePos = s.indexOf('e');
        var mant = ePos >= 0 ? s.substring(0, ePos) : s;
        final exp = ePos >= 0 ? s.substring(ePos) : '';
        if (mant.contains('.')) {
          mant = mant.replaceFirst(RegExp(r'0+$'), '');
          if (mant.endsWith('.')) mant = mant.substring(0, mant.length - 1);
        }
        s = mant + exp;
      }
      return conv == 'G' ? s.toUpperCase() : s;
  }
}

/// [d] with [prec] digits after the point, from its exact value, as the
/// boards' C library prints it: every digit kept past Dart's own 20 and
/// 1e21, and an exact tie rounded to even (2.5 is 2, 0.125 is 0.12).
String _fixed(double d, int prec) {
  final (n, den) = _exact(d.abs());
  final scaled = _roundDiv(n * BigInt.from(10).pow(prec), den);
  var digits = scaled.toString().padLeft(prec + 1, '0');
  if (prec > 0) {
    digits =
        '${digits.substring(0, digits.length - prec)}.'
        '${digits.substring(digits.length - prec)}';
  }
  return d.isNegative ? '-$digits' : digits;
}

/// The exact value of a finite [d] >= 0 as a fraction.
(BigInt, BigInt) _exact(double d) {
  final bits = (ByteData(8)..setFloat64(0, d)).getUint64(0);
  final exp = (bits >> 52) & 0x7FF;
  var mant = BigInt.from(bits & 0xFFFFFFFFFFFFF);
  var e = exp - 1075;
  if (exp == 0) {
    e = -1074;
  } else {
    mant += BigInt.one << 52;
  }
  return e >= 0 ? (mant << e, BigInt.one) : (mant, BigInt.one << -e);
}

/// [n] / [d] rounded to the nearest whole number, ties to even.
BigInt _roundDiv(BigInt n, BigInt d) {
  final q = n ~/ d;
  final r2 = (n - q * d) * BigInt.two;
  if (r2 > d || (r2 == d && q.isOdd)) return q + BigInt.one;
  return q;
}

String _exp(double d, int prec) {
  if (d != 0) {
    final (n, den) = _exact(d.abs());
    var x = (math.log(d.abs()) / math.ln10).floor();
    BigInt digitsAt(int x) {
      final shift = prec - x;
      return shift >= 0
          ? _roundDiv(n * BigInt.from(10).pow(shift), den)
          : _roundDiv(n, den * BigInt.from(10).pow(-shift));
    }

    var m = digitsAt(x);
    final top = BigInt.from(10).pow(prec + 1);
    if (m >= top) m = digitsAt(++x);
    if (m < top ~/ BigInt.from(10)) m = digitsAt(--x);
    final t = m.toString();
    final es = x.abs().toString().padLeft(2, '0');
    return '${d.isNegative ? '-' : ''}${t[0]}.${t.substring(1)}'
        'e${x < 0 ? '-' : '+'}$es';
  }
  final s = d.toStringAsExponential(prec);
  final parts = s.split('e');
  final e = int.parse(parts[1]);
  final es = e.abs().toString().padLeft(2, '0');
  return '${parts[0]}e${e < 0 ? '-' : '+'}$es';
}
