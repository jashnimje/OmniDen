// The interpreter's boards against the catalogue. Every Board is read
// from its file in boards/, and this proves each fact the interpreter reads
// is the one its board file gives, so a change to the view shows here.
import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:omniden_interp/omniden_interp.dart' as interp;
import 'package:omniden_interp/testing.dart' show FakeHal;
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

      test('the serial objects, touch width, ADC widths, sleep wakes, LEDC '
          'groups and GPIO count', () {
        expect(ib.serialPorts, f.serialPorts);
        expect(ib.touchBits, f.touchBits ?? 16);
        expect(ib.adcWidths, f.adcWidths);
        expect(ib.deepSleepWakeups, f.deepSleepWakeups);
        expect(ib.ledcGroups, b.pwm?.kind == 'ledc' ? b.pwm!.groups : 1);
        expect(ib.gpioCount, b.gpios.last + 1);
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

  // What the interpreter keyed on board ids before these facts were in the
  // board files, pinned so a board file edit that changes one shows here.
  group('the values the id switches gave', () {
    String out(String body, interp.Board board) {
      final h = FakeHal();
      interp.Sketch.compile(
        'void setup() {\n  Serial.begin(115200);\n$body\n}\nvoid loop() {}\n',
        board: board,
      ).start(h).runFor(const Duration(milliseconds: 50));
      return h.serialText.trim();
    }

    bool compiles(String body, interp.Board board) {
      try {
        interp.Sketch.compile(
          'void setup() {\n$body\n}\nvoid loop() {}\n',
          board: board,
        );
        return true;
      } on interp.SketchError {
        return false;
      }
    }

    test('Serial1 on every board but the AVR ones, Serial2 on the ESP32, '
        'the S3 and the RP2 boards', () {
      for (final b in interp.Board.all) {
        expect(compiles('Serial1.begin(9600);', b), !b.isAvr, reason: b.id);
        expect(
          compiles('Serial2.begin(9600);', b),
          {'esp32', 'esp32s3', 'pico_w', 'pico2_w'}.contains(b.id),
          reason: b.id,
        );
      }
    });

    test(
      'SOC_GPIO_PIN_COUNT is 40 on the ESP32, 49 on the S3, 22 on the C3',
      () {
        expect(
          out('Serial.println(SOC_GPIO_PIN_COUNT);', interp.Board.esp32),
          '40',
        );
        expect(
          out('Serial.println(SOC_GPIO_PIN_COUNT);', interp.Board.esp32s3),
          '49',
        );
        expect(
          out('Serial.println(SOC_GPIO_PIN_COUNT);', interp.Board.esp32c3),
          '22',
        );
      },
    );

    test('analogSetWidth only on the classic ESP32, ext0 wake on all but the '
        'C3', () {
      expect(compiles('analogSetWidth(10);', interp.Board.esp32), isTrue);
      expect(compiles('analogSetWidth(10);', interp.Board.esp32s3), isFalse);
      expect(compiles('analogSetWidth(10);', interp.Board.esp32c3), isFalse);
      expect(
        compiles(
          'esp_sleep_enable_ext0_wakeup(GPIO_NUM_4, 0);',
          interp.Board.esp32,
        ),
        isTrue,
      );
      expect(
        compiles(
          'esp_sleep_enable_ext0_wakeup(GPIO_NUM_4, 0);',
          interp.Board.esp32c3,
        ),
        isFalse,
      );
    });

    test('touchRead is 16 bits on the ESP32 and 32 on the S3, and the LEDC '
        'has two timer groups only on the ESP32', () {
      expect(interp.Board.esp32.touchBits, 16);
      expect(interp.Board.esp32s3.touchBits, 32);
      expect(interp.Board.esp32.ledcGroups, 2);
      expect(interp.Board.esp32s3.ledcGroups, 1);
      expect(interp.Board.esp32c3.ledcGroups, 1);
      expect(interp.Board.esp8266.serialPorts, [0, 1]);
    });
  });
}
