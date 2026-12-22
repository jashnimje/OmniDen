// The interpreter's board table (omniden_interp Board) against the
// catalogue. There are no known differences: every fact the interpreter
// reads comes out of the board files unchanged.
import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:omniden_interp/omniden_interp.dart' as interp;
import 'package:test/test.dart';

void main() {
  final catalog = builtInCatalog;

  test('the interpreter has exactly the boards the catalogue runs on it', () {
    expect(
      {for (final b in interp.Board.all) b.id},
      {
        for (final b in catalog.boards)
          if (b.simulate.has(SimPath.interp)) b.id,
      },
    );
  });

  for (final ib in interp.Board.all) {
    group(ib.id, () {
      final b = catalog.board(ib.id);
      final f = b.interp!;

      test('widths, signedness and the core\'s names', () {
        expect(ib.name, f.name);
        expect(
          [ib.intBits, ib.doubleBits, ib.pointerBytes, ib.longBits],
          [f.intBits, f.doubleBits, f.pointerBytes, f.longBits],
        );
        expect(ib.charSigned, f.charSigned);
        expect(ib.isAvr, b.mcu.arch == 'avr');
        expect(ib.defines, f.defines);
        expect(ib.pinNames, f.pinNames);
        expect(ib.pinModes, f.pinModes);
        expect(ib.interruptModes, f.interruptModes);
        expect(ib.interruptPins, f.interruptPins);
      });

      test('memory, ADC, clock and the instruction cap', () {
        expect(ib.eepromSize, f.eepromBytes);
        expect(ib.adcBits, f.adcBits);
        expect(ib.maxOpsPerMs, f.maxOpsPerMs);
        expect(ib.cpuMhz, b.mcu.clockMhz);
        expect(ib.chipModel, f.chipModel);
      });

      test('the chip family', () {
        expect(ib.isEsp32Family, b.mcu.family == 'esp32');
        expect(ib.isEsp8266, b.mcu.family == 'esp8266');
        expect(ib.isRp2, b.mcu.family == 'rp2');
      });

      test('touch, DAC and LEDC', () {
        expect(ib.touchPins, {
          for (final g in b.pinsWith(PinCap.touch)) b.pins[g]!.touch!: g,
        });
        expect(ib.dacPins, [for (final g in b.pinsWith(PinCap.dac)) g]);
        final pwm = b.pwm;
        expect(
          ib.ledc,
          pwm != null && pwm.kind == 'ledc'
              ? (pwm.channels, pwm.maxBits)
              : (0, 0),
        );
      });

      test('the default pins of each serial port', () {
        for (var port = 0; port <= 2; port++) {
          final uart = b.buses.uart.where((u) => u.port == port).firstOrNull;
          expect(
            ib.serialPinsOf(port),
            f.serialDefaults && uart != null ? (uart.rx, uart.tx) : null,
            reason: 'port $port',
          );
        }
      });
    });
  }
}
