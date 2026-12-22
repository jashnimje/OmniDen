import 'dart:typed_data';

import '../errors.dart';
import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';

/// Preferences: the ESP32 core's key-value store in flash, on the HAL's
/// [NvStore], so what a sketch saves is there after a reset and a deep
/// sleep. It follows the core's Preferences.cpp: a namespace and keys of at
/// most 15 characters, writes refused while read-only or before begin(), and
/// a get of another type than the key was written as gives the default.
/// Floats and doubles are stored as bytes, as the core does.

class PrefsModel {
  PrefsModel(this.m);
  final Machine m;
  String? space;
  bool readOnly = false;

  NvStore get nvs => m.hal.nvs;
  bool get started => space != null;

  bool canWrite(String key) => started && !readOnly && _keyOk(key);
}

PrefsModel _p(Object? o) => o as PrefsModel;

bool _keyOk(String key) => key.isNotEmpty && key.length <= 15;

/// The NVS entries the default partition has free when nothing is stored.
const _entries = 504;

/// The PreferenceType numbers.
const _typeCodes = {
  'i8': 0,
  'u8': 1,
  'i16': 2,
  'u16': 3,
  'i32': 4,
  'u32': 5,
  'i64': 6,
  'u64': 7,
  'str': 8,
  'blob': 9,
};
const _invalid = 10;

NvValue? _read(PrefsModel p, String key) {
  if (!p.started || !_keyOk(key)) return null;
  return p.nvs.read(p.space!, key);
}

bool _write(PrefsModel p, String key, NvValue v) {
  if (!p.canWrite(key)) return false;
  p.nvs.write(p.space!, key, v);
  return true;
}

/// A put of one integer type: its NVS type, its C type and its size.
NativeFn _putInt(String type, CType Function(Types t) ty, int size) =>
    NativeFn((c) {
      c.need(2);
      final self = c.selfEv;
      final key = c.text(0);
      final v = c.arg(1, ty(c.t));
      return Bound(c.t.sizeT, (s) {
        final ok = _write(_p(self(s)), key(s) as String, NvValue(type, v(s)!));
        return ok ? size : 0;
      });
    });

NativeFn _getInt(String type, CType Function(Types t) ty) => NativeFn((c) {
  c.need(1, 2);
  final self = c.selfEv;
  final key = c.text(0);
  final t = ty(c.t);
  final dflt = c.n > 1 ? c.arg(1, t) : (_) => 0;
  return Bound(t, (s) {
    final v = _read(_p(self(s)), key(s) as String);
    if (v == null || v.type != type) return dflt(s);
    return v.value;
  });
});

List<int> _floatBytes(double v, int size) {
  final bd = ByteData(8);
  if (size == 4) {
    bd.setFloat32(0, v, Endian.little);
  } else {
    bd.setFloat64(0, v, Endian.little);
  }
  return bd.buffer.asUint8List(0, size).toList();
}

NativeFn _putFloat(int size) => NativeFn((c) {
  c.need(2);
  final self = c.selfEv;
  final key = c.text(0);
  final v = size == 4 ? c.flt(1) : c.arg(1, c.t.double_);
  return Bound(c.t.sizeT, (s) {
    final bytes = _floatBytes(v(s) as double, size);
    return _write(_p(self(s)), key(s) as String, NvValue('blob', bytes))
        ? size
        : 0;
  });
});

NativeFn _getFloat(int size) => NativeFn((c) {
  c.need(1, 2);
  final self = c.selfEv;
  final key = c.text(0);
  final ty = size == 4 ? c.t.float_ : c.t.double_;
  final dflt = c.n > 1 ? c.arg(1, ty) : (_) => 0.0;
  return Bound(ty, (s) {
    final v = _read(_p(self(s)), key(s) as String);
    if (v == null || v.type != 'blob') return dflt(s);
    final bytes = v.value as List<int>;
    // The core reads the stored bytes into the value: too many is a
    // failure, fewer leave the rest of the default in place.
    if (bytes.length > size) return dflt(s);
    final start = _floatBytes(dflt(s) as double, size);
    final bd = ByteData(8);
    for (var k = 0; k < size; k++) {
      bd.setUint8(k, k < bytes.length ? bytes[k] : start[k]);
    }
    return size == 4
        ? bd.getFloat32(0, Endian.little)
        : bd.getFloat64(0, Endian.little);
  });
});

List<int> _ptrBytes(Object? p, int n, SourceLoc loc) {
  if (p is! Ptr) throw RuntimeFault('The buffer pointer is NULL.', loc);
  return [for (var k = 0; k < n; k++) (p.plus(k).read(loc) as int) & 0xFF];
}

int _entriesOf(NvValue v) => switch (v.type) {
  'str' => 1 + ((v.value as String).length + 1 + 31) ~/ 32,
  'blob' => 1 + ((v.value as List<int>).length + 31) ~/ 32,
  _ => 1,
};

final prefsClass = NativeClass(
  'Preferences',
  construct: (c) {
    final m = c.m;
    return Bound(c.t.void_, (_) => PrefsModel(m));
  },
  methods: {
    'begin': NativeFn((c) {
      c.need(1, 3);
      final self = c.selfEv;
      final name = c.text(0);
      final ro = c.n > 1 ? c.boolean(1) : (_) => 0;
      return Bound(c.t.bool_, (s) {
        final p = _p(self(s));
        if (p.started) return 0;
        final n = name(s) as String;
        if (n.isEmpty || n.length > 15) return 0;
        p
          ..space = n
          ..readOnly = ro(s) == 1;
        return 1;
      });
    }),
    'end': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _p(self(s)).space = null);
    }),
    'clear': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) {
        final p = _p(self(s));
        if (!p.started || p.readOnly) return 0;
        p.nvs.clear(p.space!);
        return 1;
      });
    }),
    'remove': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final key = c.text(0);
      return Bound(c.t.bool_, (s) {
        final p = _p(self(s));
        final k = key(s) as String;
        if (!p.canWrite(k)) return 0;
        return p.nvs.remove(p.space!, k) ? 1 : 0;
      });
    }),
    'isKey': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final key = c.text(0);
      return Bound(
        c.t.bool_,
        (s) => _read(_p(self(s)), key(s) as String) != null ? 1 : 0,
      );
    }),
    'getType': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final key = c.text(0);
      return Bound(c.t.int_, (s) {
        final v = _read(_p(self(s)), key(s) as String);
        return v == null ? _invalid : (_typeCodes[v.type] ?? _invalid);
      });
    }),
    'freeEntries': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.sizeT, (s) {
        final nvs = _p(self(s)).nvs;
        var used = 0;
        for (final space in nvs.spaces.values) {
          used += 1;
          for (final v in space.values) {
            used += _entriesOf(v);
          }
        }
        return used >= _entries ? 0 : _entries - used;
      });
    }),
    'putChar': _putInt('i8', (t) => t.schar, 1),
    'putUChar': _putInt('u8', (t) => t.uchar, 1),
    'putShort': _putInt('i16', (t) => t.short, 2),
    'putUShort': _putInt('u16', (t) => t.ushort, 2),
    'putInt': _putInt('i32', (t) => t.long, 4),
    'putUInt': _putInt('u32', (t) => t.ulong, 4),
    'putLong': _putInt('i32', (t) => t.long, 4),
    'putULong': _putInt('u32', (t) => t.ulong, 4),
    'putLong64': _putInt('i64', (t) => t.llong, 8),
    'putULong64': _putInt('u64', (t) => t.ullong, 8),
    'putBool': NativeFn((c) {
      c.need(2);
      final self = c.selfEv;
      final key = c.text(0);
      final v = c.boolean(1);
      return Bound(
        c.t.sizeT,
        (s) =>
            _write(_p(self(s)), key(s) as String, NvValue('u8', v(s)!)) ? 1 : 0,
      );
    }),
    'getChar': _getInt('i8', (t) => t.schar),
    'getUChar': _getInt('u8', (t) => t.uchar),
    'getShort': _getInt('i16', (t) => t.short),
    'getUShort': _getInt('u16', (t) => t.ushort),
    'getInt': _getInt('i32', (t) => t.long),
    'getUInt': _getInt('u32', (t) => t.ulong),
    'getLong': _getInt('i32', (t) => t.long),
    'getULong': _getInt('u32', (t) => t.ulong),
    'getLong64': _getInt('i64', (t) => t.llong),
    'getULong64': _getInt('u64', (t) => t.ullong),
    'getBool': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final key = c.text(0);
      final dflt = c.n > 1 ? c.boolean(1) : (_) => 0;
      return Bound(c.t.bool_, (s) {
        final v = _read(_p(self(s)), key(s) as String);
        if (v == null || v.type != 'u8') return dflt(s);
        return v.value == 1 ? 1 : 0;
      });
    }),
    'putFloat': _putFloat(4),
    'getFloat': _getFloat(4),
    'putDouble': _putFloat(8),
    'getDouble': _getFloat(8),
    'putString': NativeFn((c) {
      c.need(2);
      final self = c.selfEv;
      final key = c.text(0);
      final v = c.text(1);
      return Bound(c.t.sizeT, (s) {
        final text = v(s) as String;
        return _write(_p(self(s)), key(s) as String, NvValue('str', text))
            ? text.length
            : 0;
      });
    }),
    'getString': NativeFn((c) {
      c.need(1, 3);
      final self = c.selfEv;
      final key = c.text(0);
      if (c.n == 3) {
        // getString(key, char *buf, maxLen): the length with its zero.
        final buf = c.raw(1);
        final max = c.ulong(2);
        final loc = c.loc;
        final ch = c.t.char;
        return Bound(c.t.sizeT, (s) {
          final v = _read(_p(self(s)), key(s) as String);
          if (v == null || v.type != 'str') return 0;
          final text = v.value as String;
          if (text.length + 1 > (max(s) as int)) return 0;
          final p = buf(s);
          if (p is! Ptr) throw RuntimeFault('The buffer is NULL.', loc);
          writeCString(p, text, ch, loc);
          return text.length + 1;
        });
      }
      final dflt = c.n > 1 ? c.text(1) : (_) => '';
      return Bound(c.t.string, (s) {
        final v = _read(_p(self(s)), key(s) as String);
        if (v == null || v.type != 'str') return dflt(s);
        return v.value;
      });
    }),
    'getStringLength': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final key = c.text(0);
      return Bound(c.t.sizeT, (s) {
        final v = _read(_p(self(s)), key(s) as String);
        return v == null || v.type != 'str'
            ? 0
            : (v.value as String).length + 1;
      });
    }),
    'putBytes': NativeFn((c) {
      c.need(3);
      final self = c.selfEv;
      final key = c.text(0);
      final buf = c.raw(1);
      final len = c.ulong(2);
      final loc = c.loc;
      return Bound(c.t.sizeT, (s) {
        final n = len(s) as int;
        final bytes = _ptrBytes(buf(s), n, loc);
        return _write(_p(self(s)), key(s) as String, NvValue('blob', bytes))
            ? n
            : 0;
      });
    }),
    'getBytesLength': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final key = c.text(0);
      return Bound(c.t.sizeT, (s) {
        final v = _read(_p(self(s)), key(s) as String);
        return v == null || v.type != 'blob'
            ? 0
            : (v.value as List<int>).length;
      });
    }),
    'getBytes': NativeFn((c) {
      c.need(3);
      final self = c.selfEv;
      final key = c.text(0);
      final buf = c.raw(1);
      final max = c.ulong(2);
      final loc = c.loc;
      return Bound(c.t.sizeT, (s) {
        final v = _read(_p(self(s)), key(s) as String);
        if (v == null || v.type != 'blob') return 0;
        final bytes = v.value as List<int>;
        if (bytes.length > (max(s) as int)) return 0;
        final p = buf(s);
        if (p is! Ptr) throw RuntimeFault('The buffer is NULL.', loc);
        for (var k = 0; k < bytes.length; k++) {
          p.plus(k).write(bytes[k], loc);
        }
        return bytes.length;
      });
    }),
  },
);

final preferencesLibrary = Library(
  name: 'Preferences',
  headers: const ['Preferences.h'],
  macros: const {
    'PT_I8': '0',
    'PT_U8': '1',
    'PT_I16': '2',
    'PT_U16': '3',
    'PT_I32': '4',
    'PT_U32': '5',
    'PT_I64': '6',
    'PT_U64': '7',
    'PT_STR': '8',
    'PT_BLOB': '9',
    'PT_INVALID': '10',
  },
  classes: [prefsClass],
  types: {'PreferenceType': (t) => t.int_},
);
