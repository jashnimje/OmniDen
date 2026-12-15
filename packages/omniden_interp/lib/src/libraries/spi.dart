import '../natives.dart';
import '../runtime.dart';

class SpiBus {
  SpiBus(this.m);
  final Machine m;
}

final spiClass = NativeClass(
  'SPIClass',
  construct: (c) => c.error('Use the SPI object.'),
  methods: {
    'begin': NativeFn((c) => voidCall(c, (_) {})),
    'end': NativeFn((c) => voidCall(c, (_) {})),
    'beginTransaction': NativeFn((c) => voidCall(c, (_) {})),
    'endTransaction': NativeFn((c) => voidCall(c, (_) {})),
    'setBitOrder': NativeFn((c) => voidCall(c, (_) {})),
    'setDataMode': NativeFn((c) => voidCall(c, (_) {})),
    'setClockDivider': NativeFn((c) => voidCall(c, (_) {})),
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
  construct: (c) => Bound(c.t.void_, (_) => const Object()),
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
