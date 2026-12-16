import '../natives.dart';
import '../runtime.dart';

/// The Wire (I2C) bus of one machine.
class WireBus {
  WireBus(this.m);
  final Machine m;
  int address = -1;
  final List<int> tx = [];
  final List<int> rx = [];

  /// The AVR Wire buffer is 32 bytes; longer writes are cut.
  int get limit => m.board.isAvr ? 32 : 128;
}

WireBus _bus(Object? o) => o as WireBus;

final wireClass = NativeClass(
  'TwoWire',
  construct: (c) => c.error(
    'Use the Wire object; a TwoWire cannot be made in the offline interpreter.',
  ),
  methods: {
    'begin': NativeFn((c) {
      if (c.n == 1) {
        c.error(
          'Wire.begin(address) makes the board an I2C device, which the offline interpreter does not run.',
        );
      }
      return voidCall(c, (_) {});
    }),
    'end': NativeFn((c) => voidCall(c, (_) {})),
    'setClock': NativeFn((c) => voidCall(c, (_) {})),
    'setSDA': NativeFn((c) => voidCall(c, (_) {})),
    'setSCL': NativeFn((c) => voidCall(c, (_) {})),
    'setPins': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'setTimeout': NativeFn((c) => voidCall(c, (_) {})),
    'beginTransmission': NativeFn((c) {
      c.need(1);
      final a = c.u8(0);
      final self = c.selfEv;
      return voidCall(c, (s) {
        final w = _bus(self(s));
        w.address = a(s) as int;
        w.tx.clear();
      });
    }),
    'write': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      // The AVR core's TwoWire::write of many bytes returns the count it
      // was given, stored or not; the others return the count stored.
      final givenCount = c.board.isAvr;
      if (c.n == 2) {
        final p = c.raw(0);
        final n = c.ulong(1);
        return Bound(c.t.sizeT, (s) {
          final w = _bus(self(s));
          final ptr = p(s) as Ptr;
          final count = n(s) as int;
          var put = 0;
          for (var k = 0; k < count && w.tx.length < w.limit; k++, put++) {
            w.tx.add((ptr.base[ptr.index + k] as int) & 0xFF);
          }
          return givenCount ? count : put;
        });
      }
      if (c.isText(0)) {
        final t = c.text(0);
        return Bound(c.t.sizeT, (s) {
          final w = _bus(self(s));
          final str = t(s) as String;
          var put = 0;
          for (final b in str.codeUnits) {
            if (w.tx.length >= w.limit) break;
            w.tx.add(b & 0xFF);
            put++;
          }
          return givenCount ? str.length : put;
        });
      }
      final v = c.u8(0);
      return Bound(c.t.sizeT, (s) {
        final w = _bus(self(s));
        if (w.tx.length >= w.limit) return 0;
        w.tx.add(v(s) as int);
        return 1;
      });
    }),
    'endTransmission': NativeFn((c) {
      final stop = c.n > 0 ? c.boolean(0) : (_) => 1;
      final self = c.selfEv;
      return Bound(c.t.uchar, (s) {
        final w = _bus(self(s));
        w.m.sync();
        final r = w.m.hal.i2cWrite(
          w.address,
          List.of(w.tx),
          stop: stop(s) == 1,
        );
        w.tx.clear();
        return r;
      });
    }),
    'requestFrom': NativeFn((c) {
      c.need(2, 3);
      final a = c.u8(0);
      final q = c.u8(1);
      final stop = c.n > 2 ? c.boolean(2) : (_) => 1;
      final self = c.selfEv;
      return Bound(c.t.uchar, (s) {
        final w = _bus(self(s));
        w.m.sync();
        var n = q(s) as int;
        if (n > w.limit) n = w.limit;
        final got = w.m.hal.i2cRead(a(s) as int, n, stop: stop(s) == 1);
        w.rx
          ..clear()
          ..addAll(got.take(n).map((b) => b & 0xFF));
        return w.rx.length;
      });
    }),
    'available': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) => _bus(self(s)).rx.length);
    }),
    'read': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) {
        final w = _bus(self(s));
        return w.rx.isEmpty ? -1 : w.rx.removeAt(0);
      });
    }),
    'peek': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) {
        final w = _bus(self(s));
        return w.rx.isEmpty ? -1 : w.rx.first;
      });
    }),
  },
);

final wireLibrary = Library(
  name: 'Wire',
  headers: const ['Wire.h'],
  classes: [wireClass],
  objects: {'Wire': ('TwoWire', (m) => WireBus(m))},
);
