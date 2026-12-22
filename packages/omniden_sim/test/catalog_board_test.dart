// The simulator's boards against the catalogue. Every BoardSpec is read
// from its file in boards/, and this proves each fact the simulator reads
// is the one its board file gives. The differences the old hand table had
// are settled, and each has a test below that fails if it comes back.
import 'dart:io';

import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:omniden_sim/omniden_sim.dart' as sim;
import 'package:test/test.dart';

Set<String> simUses(Board b, int gpio) {
  final p = b.pins[gpio]!;
  return {
    if (p.has(PinCap.analog)) 'analog',
    if (p.analogOnly) 'analogOnly',
    if (p.has(PinCap.inputOnly)) 'inputOnly',
    if (p.has(PinCap.strapping)) 'strapping',
    if (p.has(PinCap.flash)) 'flash',
    if (p.has(PinCap.serial)) 'serial',
    if (p.has(PinCap.usb)) 'usb',
    if (p.has(PinCap.led)) 'led',
    if (p.has(PinCap.pwm)) 'pwm',
    if (p.has(PinCap.reserved)) 'reserved',
    if (p.has(PinCap.radio)) 'radio',
  };
}

String simKind(HeaderEntry e) => switch (e.power) {
  PowerRail.gnd => 'ground',
  PowerRail.v3v3 => 'threeVolt',
  PowerRail.v5 => 'fiveVolt',
  PowerRail.vin => 'vin',
  null => 'other',
};

void main() {
  final catalog = builtInCatalog;
  final simulated = [
    for (final b in catalog.boards)
      if (b.simulate.ready.isNotEmpty) b,
  ];

  test('the simulator has exactly the boards the catalogue simulates', () {
    expect(sim.boards.keys.toSet(), {for (final b in simulated) b.id});
  });

  for (final b in simulated) {
    group(b.id, () {
      final spec = sim.boardById(b.id)!;

      test('name, supply, chip model and Wi-Fi', () {
        expect(spec.name, b.name);
        expect(spec.vinVolts, b.power.vinVolts);
        expect(spec.logicVolts, b.power.logicVolts);
        expect(spec.chip, b.simulate.chipModel);
        expect(spec.hasWifi, b.has(BoardCap.wifi));
      });

      test('the pin electrical model', () {
        final e = b.electrical!;
        final f = spec.family;
        expect(
          [f.id, f.volts, f.outputOhms, f.ratedMilliamps, f.maxMilliamps],
          [e.family, b.power.logicVolts, e.outputOhms, e.ratedMa, e.maxMa],
        );
        expect(
          [f.pullUpOhms, f.pullDownOhms, f.maxInputVolts],
          [e.pullUpOhms, e.pullDownOhms, e.maxInputVolts],
        );
      });

      test('the header: every GPIO with its labels, and the other pins', () {
        Map<int, Set<String>> labels(Iterable<(int?, String)> pins) {
          final out = <int, Set<String>>{};
          for (final (g, l) in pins) {
            if (g != null) out.putIfAbsent(g, () => {}).add(l);
          }
          return out;
        }

        String simLabel(sim.HeaderPin p) => p.label;
        expect(spec.header.length, b.physical.entries.length);
        expect(
          labels([for (final p in spec.header) (p.gpio, simLabel(p))]),
          labels([for (final e in b.physical.entries) (e.gpio, e.label)]),
        );
        final simOthers = {
          for (final p in spec.header)
            if (p.gpio == null) '${p.label} ${p.kind.name}',
        };
        final ours = {
          for (final e in b.physical.entries)
            if (e.gpio == null) '${e.label} ${simKind(e)}',
        };
        expect(simOthers, ours);
        expect(spec.gpios, b.headerGpios);
      });

      test('what every GPIO is for, on the headers or not', () {
        expect(spec.uses.keys.toSet().difference(b.pins.keys.toSet()), isEmpty);
        for (final g in b.gpios) {
          expect(
            {for (final u in spec.usesOf(g)) u.name},
            simUses(b, g),
            reason: 'GPIO $g',
          );
        }
      });

      test('buses, serial pins and pin aliases', () {
        final i2c = b.buses.i2c.firstOrNull;
        expect(spec.i2c, i2c == null ? null : (i2c.sda, i2c.scl));
        final spi = b.buses.spi.firstOrNull;
        expect(
          spec.spi,
          spi == null ? null : (spi.mosi, spi.miso, spi.sck, spi.ss),
        );
        final uart = ([
          ...b.buses.uart,
        ]..sort((x, y) => x.port.compareTo(y.port))).firstOrNull;
        expect(spec.serialPins, uart == null ? null : (uart.tx, uart.rx));
        expect(spec.aliases, b.pinAliases);
      });

      test('the ADC, the DAC and touch', () {
        final adc = b.adc!;
        expect(spec.adc.bits, adc.bits);
        if (adc.attenuation.isEmpty) {
          expect(spec.adc.ranges, isEmpty);
          expect(spec.adc.range(0), (0.0, adc.fullScale));
        } else {
          expect(spec.adc.ranges, [
            for (final r in adc.attenuation) (r.low, r.high),
          ]);
          expect(spec.adc.defaultAttenuation, adc.defaultAttenuation);
        }
        final dac = b.pinsWith(PinCap.dac)
          ..sort((x, y) => b.pins[x]!.dac!.compareTo(b.pins[y]!.dac!));
        expect(spec.dacPins, dac);
        final touch = b.pinsWith(PinCap.touch)
          ..sort((x, y) => b.pins[x]!.touch!.compareTo(b.pins[y]!.touch!));
        expect(spec.touchPins, touch);
        expect(spec.touchRisesWithFinger, b.touchRisesWithFinger);
        final adc2 = [
          for (final g in b.pinsWith(PinCap.analog))
            if (b.adcState(g) != AdcUnitState.ok) g,
        ];
        expect([...spec.adc2Pins]..sort(), adc2);
      });
    });
  }

  test('FORMAT.md carries the board table the catalogue gives', () {
    final text = File('FORMAT.md').readAsStringSync();
    expect(sim.withBoardTable(text), text, reason: 'run tool/board_table.dart');
    expect(
      sim.boardTable(),
      contains('| `pico2_w`, `pico_w` | the interpreter |'),
    );
    expect(
      sim.boardTable(),
      contains('GPIO 5 on ADC2, which the chip\'s errata'),
    );
  });

  test('GPIO lists read as words, runs of three joined', () {
    expect(
      sim.gpioWords([27, 0, 2, 4, 12, 13, 14, 15, 25, 26]),
      '0, 2, 4, 12 to 15 and 25 to 27',
    );
    expect(sim.gpioWords([25, 26]), '25 and 26');
    expect(sim.gpioWords([5]), '5');
    expect(sim.gpioWords([]), '');
  });

  test('the bench board is as tall as its longer header side, gaps '
      'counted', () {
    // The Uno's digital side: 18 pins and the gap between its headers.
    expect(sim.boardById('uno')!.headerRows, 19);
    expect(sim.benchBoardHeight(sim.boardById('uno')!), 4 + 19 + 2);
    expect(sim.boardById('esp32s3')!.headerRows, 22);
    final d13 = sim.boardById('uno')!.header.singleWhere((p) => p.gpio == 13);
    expect((d13.side, d13.place), ('right', 4));
  });

  group('the differences the hand table had, settled', () {
    test('the NodeMCU has its second LED on D0', () {
      expect(sim.boardById('esp8266')!.usesOf(16), contains(sim.PinUse.led));
      expect(sim.boardById('esp8266')!.usesOf(2), contains(sim.PinUse.led));
    });

    test('the C3\'s ADC2 is GPIO 5, which its errata say not to use', () {
      final c3 = sim.boardById('esp32c3')!;
      expect(c3.adc2Pins, [5]);
      expect(c3.adcUnusable(5), isTrue);
      expect(c3.adcBlockedByWifi(5), isFalse);
    });

    test('the Pico headers carry AGND, every supply pin as the pinout '
        'prints it', () {
      for (final id in ['pico_w', 'pico2_w']) {
        final spec = sim.boardById(id)!;
        final agnd = spec.header.where((p) => p.label == 'AGND').single;
        expect(agnd.kind, sim.BoardPinKind.ground, reason: id);
        expect((agnd.side, agnd.place), ('right', 7), reason: id);
        expect(spec.header.length, 40, reason: id);
      }
    });

    test('the A0 divider comes from the board file, on every ESP8266 board '
        'with one', () {
      List<double> a0Loads(String board) {
        final s = sim.Simulation.load(
          'format: 1\nboard: $board\nparts: []\nnets: []\n',
        );
        return [
          for (final n in s.wiring.network.nets)
            for (final e in n.elements)
              if (e is sim.Resistor && e.owner == 'board.A0') e.ohms,
        ];
      }

      expect(catalog.board('esp8266').adc!.inputOhms, 320000);
      expect(a0Loads('esp8266').toSet(), {320000});
      expect(a0Loads('d1_mini').toSet(), {320000});
      expect(a0Loads('esp32'), isEmpty);
    });

    test('the pins off the headers carry what holds them', () {
      final s3 = sim.boardById('esp32s3')!;
      expect(s3.usesOf(30), {sim.PinUse.flash});
      expect(s3.gpios, isNot(contains(30)));
      final pico = sim.boardById('pico_w')!;
      for (final g in [23, 24, 25, 29]) {
        expect(pico.usesOf(g), contains(sim.PinUse.radio), reason: 'GP$g');
      }
    });
  });

  test('the simulated ESP32-S3 reads nothing on ADC2 once Wi-Fi is on, as '
      'the real board does', () {
    final s = sim.Simulation.load(
      'format: 1\nboard: esp32s3\n'
      'parts: [{id: a, kind: resistor, props: {ohms: 10000}}, {id: b, kind: resistor, props: {ohms: 10000}}]\n'
      'nets: [[board.3V3, a.a], [a.b, b.a, board.12, board.4], [b.b, board.GND]]\n'
      'network: {wifi: [{ssid: Home, password: password1}]}\n',
      sketch: '''
#include <WiFi.h>
void setup() {
  Serial.begin(115200);
  Serial.println(analogRead(12));
  WiFi.begin("Home", "password1");
  while (WiFi.status() != WL_CONNECTED) delay(100);
  Serial.println(analogRead(12));
  Serial.println(analogRead(4));
}
void loop() {}
''',
    );
    s.runFor(const Duration(seconds: 3));
    final lines = s.serialText.trim().split('\r\n');
    expect(int.parse(lines[0]), greaterThan(1000));
    expect(lines[1], '0');
    expect(int.parse(lines[2]), greaterThan(1000));
    final warning = s.problems.singleWhere((p) => p.code == 'adc2_with_wifi');
    // Worded from the S3's own pins, not the classic ESP32's.
    expect(
      warning.physics,
      'The ESP32-S3 DevKitC-1\'s Wi-Fi radio uses ADC2, so analogRead on GPIO '
      '11 to 20 fails; use GPIO 1 to 10.',
    );
  });

  test('the ESP32\'s ADC2 warning names its own pins', () {
    final s = sim.Simulation.load(
      'format: 1\nboard: esp32\n'
      'parts: [{id: a, kind: resistor, props: {ohms: 10000}}]\n'
      'nets: [[board.3V3, a.a], [a.b, board.IO4]]\n'
      'network: {wifi: [{ssid: Home, password: password1}]}\n',
      sketch: '''
#include <WiFi.h>
void setup() {
  WiFi.begin("Home", "password1");
  while (WiFi.status() != WL_CONNECTED) delay(100);
  analogRead(4);
}
void loop() {}
''',
    );
    s.runFor(const Duration(seconds: 3));
    expect(
      s.problems.singleWhere((p) => p.code == 'adc2_with_wifi').physics,
      'The ESP32 DevKitC\'s Wi-Fi radio uses ADC2, so analogRead on GPIO 0, '
      '2, 4, 12 to 15 and 25 to 27 fails; use GPIO 32 to 36 and 39.',
    );
  });

  test('the C3 never reads GPIO 5, Wi-Fi or not, and says why', () {
    final s = sim.Simulation.load(
      'format: 1\nboard: esp32c3\n'
      'parts: [{id: a, kind: resistor, props: {ohms: 10000}}, {id: b, kind: resistor, props: {ohms: 10000}}]\n'
      'nets: [[board.3V3, a.a], [a.b, b.a, board.IO5, board.IO4], [b.b, board.GND]]\n',
      sketch: '''
void setup() {
  Serial.begin(115200);
  Serial.println(analogRead(5));
  Serial.println(analogRead(4));
}
void loop() {}
''',
    );
    s.runFor(const Duration(milliseconds: 200));
    final lines = s.serialText.trim().split('\r\n');
    expect(lines[0], '0');
    expect(int.parse(lines[1]), greaterThan(1000));
    final warning = s.problems.singleWhere((p) => p.code == 'adc2_unusable');
    expect(warning.message, contains('ADC2'));
    expect(warning.physics, endsWith('use GPIO 0 to 4.'));
  });
}
