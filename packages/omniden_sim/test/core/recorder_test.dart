import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

/// The levels [sim] recorded on [gpio], as (microseconds, level) pairs.
List<(double, bool?)> _levels(Simulation sim, int gpio) => [
  for (final c in sim.history(gpio)) (c.time / nsPerUs, c.level),
];

void main() {
  group('the SPI hardware in the pin history', () {
    const sketch = '''
#include <SPI.h>
void setup() {
  pinMode(10, OUTPUT);
  digitalWrite(10, HIGH);
  SPI.begin();
  digitalWrite(10, LOW);
  SPI.transfer(0xA5);
  SPI.transfer(0x0F);
  digitalWrite(10, HIGH);
}
void loop() {}
''';

    test('each byte clocks SCK eight times with its bits on MOSI, highest '
        'first, and MISO floats with nothing selected', () {
      final sim = Simulation.load('format: 1\nboard: uno\n', sketch: sketch);
      sim.runFor(const Duration(milliseconds: 5));
      expect(sim.spiLog, hasLength(2));
      final first = sim.spiLog.first;
      expect(first.mosi, 0xA5);
      expect(first.miso, 0xff);
      expect(first.answered, isFalse);
      expect(first.clocking.bitNs, 1000);
      // The second byte follows the first on the lines, even though the
      // interpreter's transfers take no time.
      expect(sim.spiLog.last.time, first.end);
      final sck = _levels(sim, 13).where((l) => l.$1 >= first.time / 1000);
      expect(sck.where((l) => l.$2 == true), hasLength(16));
      // Mode 0: the clock rises half way through each bit.
      final rises = [
        for (final l in sck)
          if (l.$2 == true) l.$1,
      ];
      expect(rises.first, first.time / 1000 + 0.5);
      expect(rises[1] - rises[0], 1);
      // 0xA5 is 10100101: MOSI at each bit's start.
      bool? at(double us) {
        bool? level;
        for (final l in _levels(sim, 11)) {
          if (l.$1 <= us) level = l.$2;
        }
        return level;
      }

      final start = first.time / 1000;
      expect(
        [for (var i = 0; i < 8; i++) at(start + i + 0.5)],
        [true, false, true, false, false, true, false, true],
      );
      expect(_levels(sim, 12).last.$2, isNull);
      sim.dispose().ignore();
    });

    test('a reset clears the record with the rest of the history', () {
      final sim = Simulation.load('format: 1\nboard: uno\n', sketch: sketch);
      sim.runFor(const Duration(milliseconds: 5));
      expect(sim.spiLog, isNotEmpty);
      sim.reset();
      expect(sim.spiLog, isEmpty);
      sim.runFor(const Duration(milliseconds: 5));
      expect(sim.spiLog, hasLength(2));
      sim.dispose().ignore();
    });

    test('the bus reports how a byte was clocked and whether a device '
        'answered', () {
      final bus = SpiBus();
      final seen = <(int, int, int, bool)>[];
      bus.onTransfer = (mosi, miso, c, answered) =>
          seen.add((mosi, miso, c.mode, answered));
      bus.transfer(
        0x42,
        clocking: const SpiClocking(bitNs: 500, cpol: true, cpha: true),
      );
      expect(seen.single, (0x42, 0xff, 3, false));
      expect(const SpiClocking(bitNs: 500).hz, 2e6);
    });
  });

  group('LED frames', () {
    test('every frame the sketch sends is recorded with its pin and time, '
        'with or without a strip there', () {
      const sketch = '''
#include <Adafruit_NeoPixel.h>
Adafruit_NeoPixel px(1, 38, NEO_GRB + NEO_KHZ800);
void setup() {
  px.begin();
  px.setPixelColor(0, px.Color(40, 0, 0));
  px.show();
  delay(10);
  px.setPixelColor(0, px.Color(0, 0, 9));
  px.show();
}
void loop() {}
''';
      final sim = Simulation.load(
        'format: 1\nboard: esp32s3\n',
        sketch: sketch,
      );
      sim.runFor(const Duration(milliseconds: 50));
      expect(sim.ledFrames, hasLength(2));
      expect(sim.ledFrames.first.gpio, 38);
      expect(sim.ledFrames.first.bytes, [0, 40, 0]);
      expect(sim.ledFrames.last.bytes, [0, 0, 9]);
      expect(
        sim.ledFrames.last.time - sim.ledFrames.first.time,
        greaterThanOrEqualTo(10 * nsPerMs),
      );
      sim.dispose().ignore();
    });
  });

  group('a capacitor', () {
    test('holds the voltage across its legs and passes no DC', () {
      final sim = Simulation.load(
        'format: 1\nboard: uno\nparts:\n'
        '  - {id: c1, kind: capacitor, props: {farads: 100e-9}}\n'
        'nets:\n  - [board.5V, c1.a]\n  - [board.GND, c1.b]\n',
      );
      sim.runFor(const Duration(milliseconds: 1));
      expect(sim.partState('c1')['volts'], closeTo(5, 1e-6));
      expect(sim.partState('c1')['farads'], 100e-9);
      expect(sim.problems.where((p) => p.severity == Severity.danger), isEmpty);
      sim.dispose().ignore();
    });
  });

  group('a DIP chip', () {
    test('has two rows of pins three holes apart, pin 1 to n/2 along the '
        'first and back along the second', () {
      final fp = footprintOfKind('shift_register_74hc595');
      expect(fp.dip, isTrue);
      expect(fp.offsets, [0, 1, 2, 3, 4, 5, 6, 7, 7, 6, 5, 4, 3, 2, 1, 0]);
      expect(fp.rows, [for (var i = 0; i < 16; i++) i < 8 ? 0 : dipRowGap]);
      expect(fp.length, 7);
    });

    test('seats across the centre channel either way round, and not in one '
        'row', () {
      final kind = partKindById['shift_register_74hc595']!;
      final bb = Breadboard('half');
      final names = [for (final p in kind.pins) p.name];
      Map<String, String> seat(List<String> holes) => {
        for (final (i, n) in names.indexed) n: holes[i],
      };
      final notchLeft = seat([
        for (var c = 1; c <= 8; c++) 'f$c',
        for (var c = 8; c >= 1; c--) 'e$c',
      ]);
      expect(placeForSeat(kind, notchLeft, bb).rot, 90);
      final notchRight = seat([
        for (var c = 8; c >= 1; c--) 'e$c',
        for (var c = 1; c <= 8; c++) 'f$c',
      ]);
      expect(placeForSeat(kind, notchRight, bb).rot, 270);
      final oneRow = seat([for (var c = 1; c <= 16; c++) 'a$c']);
      expect(
        () => placeForSeat(kind, oneRow, bb),
        throwsA(
          isA<BenchError>().having(
            (e) => e.message,
            'message',
            contains('across the centre channel'),
          ),
        ),
      );
    });
  });
}
