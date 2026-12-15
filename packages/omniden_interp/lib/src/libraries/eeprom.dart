import 'dart:typed_data';

import '../board.dart';
import '../compiler.dart';
import '../errors.dart';
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';

class EepromModel {
  EepromModel(this.m);
  final Machine m;

  int get size => m.board.eepromSize;

  int read(int a, SourceLoc loc) {
    _check(a, loc);
    return m.hal.eepromRead(a) & 0xFF;
  }

  void write(int a, int v, SourceLoc loc) {
    _check(a, loc);
    m.sync();
    m.hal.eepromWrite(a, v & 0xFF);
  }

  void _check(int a, SourceLoc loc) {
    if (a < 0 || a >= size) {
      throw RuntimeFault(
        'EEPROM address $a is outside the $size bytes of EEPROM on ${m.board.name}.',
        loc,
      );
    }
  }
}

EepromModel _ee(Object? o) => o as EepromModel;

/// The bytes of [v], a value of [ty], in the board's little-endian layout.
List<int> _bytesOf(Object? v, CType ty, Board b, SourceLoc loc) {
  switch (ty) {
    case IntType():
      final n = ty.bits ~/ 8;
      final x = v as int;
      return [for (var k = 0; k < n; k++) (x >> (8 * k)) & 0xFF];
    case FloatType():
      final bd = ByteData(8);
      if (ty.bits == 32) {
        bd.setFloat32(0, v as double, Endian.little);
        return bd.buffer.asUint8List(0, 4).toList();
      }
      bd.setFloat64(0, v as double, Endian.little);
      return bd.buffer.asUint8List(0, 8).toList();
    case ArrayType():
      return [
        for (final e in v as List<Object?>) ..._bytesOf(e, ty.elem, b, loc),
      ];
    case StructType():
      final out = <int>[];
      final list = v as List<Object?>;
      for (final f in ty.fields) {
        final a = f.type.align(b);
        while (out.length % a != 0) {
          out.add(0);
        }
        out.addAll(_bytesOf(list[f.index], f.type, b, loc));
      }
      while (out.length < ty.size(b)) {
        out.add(0);
      }
      return out;
    default:
      throw unsupported('EEPROM.get and put with a ${ty.name}', loc);
  }
}

/// A value of [ty] from [bytes] starting at [at]; returns the value.
Object? _valueOf(List<int> bytes, int at, CType ty, Board b, SourceLoc loc) {
  switch (ty) {
    case IntType():
      final n = ty.bits ~/ 8;
      var x = 0;
      for (var k = n - 1; k >= 0; k--) {
        x = (x << 8) | bytes[at + k];
      }
      return ty.wrap(x);
    case FloatType():
      final bd = ByteData(8);
      final n = ty.bits ~/ 8;
      for (var k = 0; k < n; k++) {
        bd.setUint8(k, bytes[at + k]);
      }
      return ty.bits == 32
          ? bd.getFloat32(0, Endian.little)
          : bd.getFloat64(0, Endian.little);
    case ArrayType():
      final es = ty.elem.size(b);
      return [
        for (var k = 0; k < (ty.length ?? 0); k++)
          _valueOf(bytes, at + k * es, ty.elem, b, loc),
      ];
    case StructType():
      final out = List<Object?>.filled(ty.fields.length, null);
      var off = 0;
      for (final f in ty.fields) {
        final a = f.type.align(b);
        off = (off + a - 1) ~/ a * a;
        out[f.index] = _valueOf(bytes, at + off, f.type, b, loc);
        off += f.type.size(b);
      }
      return out;
    default:
      throw unsupported('EEPROM.get and put with a ${ty.name}', loc);
  }
}

final eepromClass = NativeClass(
  'EEPROMClass',
  construct: (c) => c.error('Use the EEPROM object.'),
  indexType: null,
  methods: {
    'read': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final a = c.int_(0);
      final loc = c.loc;
      return Bound(c.t.uchar, (s) => _ee(self(s)).read(a(s) as int, loc));
    }),
    'write': NativeFn((c) => _write(c)),
    'update': NativeFn((c) => _write(c)),
    'length': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.uint, (s) => _ee(self(s)).size);
    }),
    'begin': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'commit': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'end': NativeFn((c) => voidCall(c, (_) {})),
    'get': NativeFn((c) {
      c.need(2);
      final self = c.selfEv;
      final a = c.int_(0);
      final lv = c.lvalue(1);
      final ty = c.type(1);
      final b = c.board;
      final loc = c.loc;
      final n = ty.size(b);
      return voidCall(c, (s) {
        final ee = _ee(self(s));
        final start = a(s) as int;
        final bytes = [for (var k = 0; k < n; k++) ee.read(start + k, loc)];
        lv.set(s, _valueOf(bytes, 0, ty, b, loc));
      });
    }),
    'put': NativeFn((c) {
      c.need(2);
      final self = c.selfEv;
      final a = c.int_(0);
      final ty = c.type(1);
      final v = c.raw(1);
      final b = c.board;
      final loc = c.loc;
      if (ty is StringType || ty is PointerType) {
        throw unsupported(
          'EEPROM.put with a ${ty.name}, which stores a memory address',
          loc,
        );
      }
      return voidCall(c, (s) {
        final ee = _ee(self(s));
        final start = a(s) as int;
        final bytes = _bytesOf(
          ty is ArrayType ? (c.args[1].get(s)) : v(s),
          ty,
          b,
          loc,
        );
        for (var k = 0; k < bytes.length; k++) {
          if (ee.read(start + k, loc) != bytes[k]) {
            ee.write(start + k, bytes[k], loc);
          }
        }
      });
    }),
  },
);

Bound _write(CallCtx c) {
  c.need(2);
  final self = c.selfEv;
  final a = c.int_(0);
  final v = c.u8(1);
  final loc = c.loc;
  return voidCall(c, (s) => _ee(self(s)).write(a(s) as int, v(s) as int, loc));
}

final _eepromIndexed = NativeClass(
  'EEPROMClass',
  construct: eepromClass.construct,
  methods: eepromClass.methods,
  indexType: IntType(8, false, 'uint8_t'),
  indexer: (c) {
    final self = c.selfEv;
    final a = c.int_(0);
    final loc = c.loc;
    return LValue(
      (s) => _ee(self(s)).read(a(s) as int, loc),
      (s, v) => _ee(self(s)).write(a(s) as int, v as int, loc),
      (s) => throw RuntimeFault(
        'A pointer into EEPROM is not supported; use EEPROM.read and EEPROM.write.',
        loc,
      ),
      simple: true,
    );
  },
);

Library eepromLibrary(Board b) => Library(
  name: 'EEPROM',
  headers: const ['EEPROM.h'],
  classes: [_eepromIndexed],
  objects: {'EEPROM': ('EEPROMClass', (m) => EepromModel(m))},
);
