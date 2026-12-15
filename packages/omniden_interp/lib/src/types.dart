import 'dart:typed_data';

import 'board.dart';

/// A C++ type as the interpreter sees it.
sealed class CType {
  const CType();

  /// `sizeof` on the board.
  int size(Board b);
  int align(Board b) => size(b).clamp(1, b.intBits == 16 ? 1 : 8);

  String get name;

  bool get isInt => this is IntType;
  bool get isFloat => this is FloatType;
  bool get isArith => this is IntType || this is FloatType;
  bool get isPointer => this is PointerType;
  bool get isScalar => isArith || isPointer || this is FuncType;
  bool get isVoid => this is VoidType;

  /// The type an expression of this type has as a value: arrays become
  /// pointers to their first element and references are seen through.
  CType get decayed => this;

  @override
  String toString() => name;
}

/// `auto`, replaced by the initializer's type.
class AutoType extends CType {
  const AutoType();
  @override
  int size(Board b) => 0;
  @override
  String get name => 'auto';
}

class VoidType extends CType {
  const VoidType();
  @override
  int size(Board b) => 1;
  @override
  String get name => 'void';
}

enum IntKind { normal, boolean, char, enumeration }

class IntType extends CType {
  IntType(this.bits, this.signed, this.name, [this.kind = IntKind.normal])
    : mask = bits == 64 ? -1 : (1 << bits) - 1;

  final int bits;
  final bool signed;
  @override
  final String name;
  final IntKind kind;
  final int mask;

  bool get isBool => kind == IntKind.boolean;
  bool get isChar => kind == IntKind.char;
  bool get isU64 => bits == 64 && !signed;

  /// Wraps [v] to this type, the way storing it in a variable does.
  int wrap(int v) {
    if (kind == IntKind.boolean) return v != 0 ? 1 : 0;
    if (bits == 64) return v;
    if (signed) return v.toSigned(bits);
    return v & mask;
  }

  int get minValue => signed ? -(1 << (bits - 1)) : 0;
  int get maxValue => signed ? (1 << (bits - 1)) - 1 : (bits == 64 ? -1 : mask);

  @override
  int size(Board b) => bits ~/ 8;

  @override
  bool operator ==(Object other) =>
      other is IntType &&
      other.bits == bits &&
      other.signed == signed &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(bits, signed, kind);
}

class EnumType extends IntType {
  EnumType(String name, int bits, {this.scoped = false})
    : super(bits, true, name, IntKind.enumeration);

  final bool scoped;
  final Map<String, int> values = {};

  @override
  bool operator ==(Object other) => identical(this, other);
  @override
  int get hashCode => identityHashCode(this);
}

final _f32 = Float32List(1);

/// Rounds a Dart double to the nearest 32-bit float.
double toF32(double v) {
  _f32[0] = v;
  return _f32[0];
}

class FloatType extends CType {
  FloatType(this.bits, this.name);

  final int bits;
  @override
  final String name;

  double round(double v) => bits == 32 ? toF32(v) : v;

  @override
  int size(Board b) => bits ~/ 8;

  @override
  bool operator ==(Object other) => other is FloatType && other.bits == bits;
  @override
  int get hashCode => bits;
}

class PointerType extends CType {
  PointerType(this.target, {this.constTarget = false});

  final CType target;
  final bool constTarget;

  @override
  int size(Board b) => b.pointerBytes;

  @override
  String get name => '${target.name}*';

  @override
  bool operator ==(Object other) =>
      other is PointerType && other.target == target;
  @override
  int get hashCode => target.hashCode ^ 0x55;
}

class RefType extends CType {
  RefType(this.target);

  final CType target;

  @override
  int size(Board b) => target.size(b);

  @override
  String get name => '${target.name}&';

  @override
  CType get decayed => target.decayed;
}

class ArrayType extends CType {
  ArrayType(this.elem, this.length);

  final CType elem;

  /// Null for `int a[]` before its initializer gives the length.
  final int? length;

  @override
  int size(Board b) => elem.size(b) * (length ?? 0);
  @override
  int align(Board b) => elem.align(b);

  @override
  String get name => '${elem.name}[${length ?? ''}]';

  @override
  CType get decayed => PointerType(elem);

  @override
  bool operator ==(Object other) =>
      other is ArrayType && other.elem == elem && other.length == length;
  @override
  int get hashCode => elem.hashCode * 31 + (length ?? 0);
}

class FuncType extends CType {
  FuncType(this.ret, this.params);

  final CType ret;
  final List<CType> params;

  @override
  int size(Board b) => b.pointerBytes;

  @override
  String get name => '${ret.name}(${params.map((p) => p.name).join(', ')})';
}

class Field {
  Field(this.name, this.type, this.index, {this.init, this.isStatic = false});

  final String name;
  final CType type;
  final int index;

  /// A default member initializer, kept as parsed syntax.
  final Object? init;
  final bool isStatic;
}

/// A struct or class the sketch declares.
class StructType extends CType {
  StructType(this.name, {this.isClass = false});

  @override
  final String name;
  final bool isClass;
  final List<Field> fields = [];

  /// Methods by name; each name may have overloads.
  final Map<String, List<Object>> methods = {};
  final List<Object> constructors = [];

  /// Static members, each a global slot once compiled.
  final Map<String, Object> statics = {};
  bool complete = false;

  Field? field(String n) {
    for (final f in fields) {
      if (f.name == n) return f;
    }
    return null;
  }

  @override
  int size(Board b) {
    var off = 0;
    var maxAlign = 1;
    for (final f in fields) {
      final a = f.type.align(b);
      if (a > maxAlign) maxAlign = a;
      off = (off + a - 1) ~/ a * a;
      off += f.type.size(b);
    }
    off = (off + maxAlign - 1) ~/ maxAlign * maxAlign;
    return off == 0 ? 1 : off;
  }

  @override
  int align(Board b) {
    var m = 1;
    for (final f in fields) {
      final a = f.type.align(b);
      if (a > m) m = a;
    }
    return m;
  }

  @override
  bool operator ==(Object other) => identical(this, other);
  @override
  int get hashCode => identityHashCode(this);
}

/// The core `String` class.
class StringType extends CType {
  const StringType();
  @override
  int size(Board b) => b.intBits == 16 ? 6 : 12;
  @override
  String get name => 'String';
}

/// A class one of the built-in library models provides, such as `Servo`.
class NativeType extends CType {
  NativeType(this.name, this.cls);

  @override
  final String name;

  /// The library class, typed loosely to keep this file free of the
  /// library code.
  final Object cls;

  @override
  int size(Board b) => 8;

  @override
  bool operator ==(Object other) => other is NativeType && other.name == name;
  @override
  int get hashCode => name.hashCode;
}

/// The integer and floating types of one board.
class Types {
  Types(this.board)
    : int_ = IntType(board.intBits, true, 'int'),
      uint = IntType(board.intBits, false, 'unsigned int'),
      char = IntType(8, board.charSigned, 'char', IntKind.char),
      double_ = FloatType(board.doubleBits, 'double');

  final Board board;

  final bool_ = IntType(8, false, 'bool', IntKind.boolean);
  final IntType char;
  final schar = IntType(8, true, 'signed char');
  final uchar = IntType(8, false, 'unsigned char');
  final short = IntType(16, true, 'short');
  final ushort = IntType(16, false, 'unsigned short');
  final IntType int_;
  final IntType uint;
  final long = IntType(32, true, 'long');
  final ulong = IntType(32, false, 'unsigned long');
  final llong = IntType(64, true, 'long long');
  final ullong = IntType(64, false, 'unsigned long long');
  final float_ = FloatType(32, 'float');
  final FloatType double_;
  final void_ = const VoidType();
  final string = const StringType();

  IntType get sizeT => board.intBits == 16 ? uint : ulong;

  /// The C integer promotions: anything narrower than `int` becomes `int`.
  IntType promote(IntType t) {
    if (t.bits < int_.bits) return int_;
    if (t.kind != IntKind.normal) return t.signed ? int_ : uint;
    return t;
  }

  /// The usual arithmetic conversions for two operands.
  CType common(CType a, CType b) {
    if (a is FloatType || b is FloatType) {
      final ab = a is FloatType ? a.bits : 0;
      final bb = b is FloatType ? b.bits : 0;
      return ab >= bb ? a : b;
    }
    final x = promote(a as IntType);
    final y = promote(b as IntType);
    if (x.signed == y.signed) return x.bits >= y.bits ? x : y;
    final u = x.signed ? y : x;
    final s = x.signed ? x : y;
    if (u.bits >= s.bits) return u.bits == s.bits ? _unsignedOf(s) : u;
    return s;
  }

  IntType _unsignedOf(IntType s) {
    if (s.bits == 64) return ullong;
    if (s.bits == 32) {
      return s.name == 'long' ? ulong : (int_.bits == 32 ? uint : ulong);
    }
    return uint;
  }

  /// The type of an integer literal, from its value, base and suffix.
  IntType literal(
    int value, {
    required bool unsignedSuffix,
    required int longs,
    required int radix,
  }) {
    final candidates = <IntType>[];
    final decimal = radix == 10;
    if (longs == 0) {
      candidates.add(int_);
      if (!decimal || unsignedSuffix) candidates.add(uint);
    }
    if (longs <= 1) {
      candidates.add(long);
      if (!decimal || unsignedSuffix) candidates.add(ulong);
    }
    candidates.add(llong);
    if (!decimal || unsignedSuffix) candidates.add(ullong);
    for (final c in candidates) {
      if (unsignedSuffix && c.signed) continue;
      if (_fits(value, c)) return c;
    }
    return ullong;
  }

  bool _fits(int v, IntType t) {
    if (t.bits == 64) return t.signed ? v >= 0 : true;
    return v >= t.minValue && v <= t.maxValue;
  }

  /// A type for a fixed-width name such as `uint16_t`, or null.
  CType? named(String n) => switch (n) {
    'int8_t' => schar,
    'uint8_t' || 'byte' => uchar,
    'int16_t' => short,
    'uint16_t' || 'word' => ushort,
    'int32_t' => long,
    'uint32_t' => ulong,
    'int64_t' => llong,
    'uint64_t' => ullong,
    'size_t' => sizeT,
    'boolean' => bool_,
    'ssize_t' || 'ptrdiff_t' || 'intptr_t' => board.intBits == 16 ? int_ : long,
    'uintptr_t' => board.intBits == 16 ? uint : ulong,
    'String' => string,
    _ => null,
  };
}
