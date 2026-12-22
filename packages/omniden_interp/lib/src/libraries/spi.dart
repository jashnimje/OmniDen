import '../natives.dart';
import '../runtime.dart';

class SpiBus {
  SpiBus(this.m);
  final Machine m;

  /// The bus settings now: 1 MHz, the highest bit first, mode 0 until the
  /// sketch asks for others.
  int hz = 1000000;
  bool msbFirst = true;
  int mode = 0;

  void apply() => m.hal.spiSettings(hz, msbFirst: msbFirst, mode: mode);
}

/// `SPISettings(clock, bitOrder, dataMode)`: SPISettings() is 4 MHz, the
/// highest bit first, mode 0, as the cores make it.
class SpiSettingsValue {
  const SpiSettingsValue(this.hz, this.msbFirst, this.mode);
  final int hz;
  final bool msbFirst;
  final int mode;
}

/// A mode as the sketch wrote it: the AVR core's SPI_MODE1 is 0x04, the
/// ESP32 and Pico cores' is 1.
int spiModeOf(int v) => v & 0x0C != 0 && v & 0x03 == 0 ? v >> 2 : v & 0x03;

/// SPI_CLOCK_DIV2 to SPI_CLOCK_DIV128 on the AVR core: the codes it writes
/// to SPCR and SPSR, by divider.
const _avrDividers = {
  0x04: 2,
  0x00: 4,
  0x05: 8,
  0x01: 16,
  0x06: 32,
  0x02: 64,
  0x03: 128,
};

SpiBus _bus(Object? o) => o as SpiBus;

NativeFn _setting(void Function(SpiBus b, int v) f) => NativeFn((c) {
  c.need(1);
  final self = c.selfEv;
  final v = c.ulong(0);
  return voidCall(c, (s) {
    final b = _bus(self(s));
    f(b, v(s) as int);
    b.apply();
  });
});

final spiClass = NativeClass(
  'SPIClass',
  construct: (c) => c.error('Use the SPI object.'),
  methods: {
    'begin': NativeFn((c) => voidCall(c, (_) {})),
    'end': NativeFn((c) => voidCall(c, (_) {})),
    'beginTransaction': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final settings = c.raw(0);
      return voidCall(c, (s) {
        final b = _bus(self(s));
        final v = settings(s) as SpiSettingsValue;
        b
          ..hz = v.hz
          ..msbFirst = v.msbFirst
          ..mode = v.mode
          ..apply();
      });
    }),
    'endTransaction': NativeFn((c) => voidCall(c, (_) {})),
    'setBitOrder': _setting((b, v) => b.msbFirst = v != 0),
    'setDataMode': _setting((b, v) => b.mode = spiModeOf(v)),
    'setFrequency': _setting((b, v) => b.hz = v),
    'setClockDivider': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.ulong(0);
      final cpu = c.board.cpuMhz * 1000000;
      return voidCall(c, (s) {
        final b = _bus(self(s));
        final div = _avrDividers[v(s) as int];
        if (div == null) return;
        b
          ..hz = cpu ~/ div
          ..apply();
      });
    }),
    // The Pico core's pin choices, before begin(). The simulated bus is on
    // the board's SPI pins.
    for (final pin in const [
      'setRX',
      'setTX',
      'setSCK',
      'setCS',
      'setMISO',
      'setMOSI',
    ])
      pin: NativeFn((c) {
        c.need(1);
        return Bound(c.t.bool_, (_) => 1);
      }),
    'transfer': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      if (c.n == 2) {
        final p = c.raw(0);
        final n = c.ulong(1);
        return voidCall(c, (s) {
          final bus = self(s) as SpiBus;
          final ptr = p(s) as Ptr;
          bus.m.sync();
          for (var k = 0; k < (n(s) as int); k++) {
            final at = ptr.plus(k);
            at.write(
              bus.m.hal.spiTransfer((at.read(null) as int) & 0xFF),
              null,
            );
          }
        });
      }
      final v = c.u8(0);
      return Bound(c.t.uchar, (s) {
        final bus = self(s) as SpiBus;
        bus.m.sync();
        return bus.m.hal.spiTransfer(v(s) as int) & 0xFF;
      });
    }),
    'transfer16': NativeFn((c) {
      final self = c.selfEv;
      final v = c.u16(0);
      return Bound(c.t.ushort, (s) {
        final bus = self(s) as SpiBus;
        final x = v(s) as int;
        bus.m.sync();
        final hi = bus.m.hal.spiTransfer(x >> 8) & 0xFF;
        final lo = bus.m.hal.spiTransfer(x & 0xFF) & 0xFF;
        return (hi << 8) | lo;
      });
    }),
  },
);

final settingsClass = NativeClass(
  'SPISettings',
  construct: (c) {
    c.need(0, 3);
    if (c.n == 0) {
      return Bound(c.t.void_, (_) => const SpiSettingsValue(4000000, true, 0));
    }
    c.need(3);
    final hz = c.ulong(0), order = c.u8(1), mode = c.u8(2);
    return Bound(
      c.t.void_,
      (s) => SpiSettingsValue(
        hz(s) as int,
        order(s) != 0,
        spiModeOf(mode(s) as int),
      ),
    );
  },
);

final spiLibrary = Library(
  name: 'SPI',
  headers: const ['SPI.h'],
  classes: [spiClass, settingsClass],
  macros: const {
    'MSBFIRST': '1',
    'LSBFIRST': '0',
    'SPI_MODE0': '0x00',
    'SPI_MODE1': '0x04',
    'SPI_MODE2': '0x08',
    'SPI_MODE3': '0x0C',
    'SPI_CLOCK_DIV2': '0x04',
    'SPI_CLOCK_DIV4': '0x00',
    'SPI_CLOCK_DIV8': '0x05',
    'SPI_CLOCK_DIV16': '0x01',
  },
  objects: {'SPI': ('SPIClass', (m) => SpiBus(m))},
);
