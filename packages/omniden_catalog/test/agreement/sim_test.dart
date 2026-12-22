// The simulator's board table (omniden_sim BoardSpec) against the catalogue.
// The catalogue view of each fact is built here, from the board files, and
// must equal what the simulator carries, apart from the differences listed
// below with their reasons. The consumer switch replaces BoardSpec with this
// view and empties the list.
import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:omniden_sim/omniden_sim.dart' as sim;
import 'package:test/test.dart';

/// Facts the catalogue has and the simulator does not, each as
/// `board gpio use` with its reason. A pin use the simulator gains removes
/// its line here, and a new difference fails until it is listed.
const knownDifferences = {
  // The NodeMCU has a second LED on D0 (the core's board notes). Nothing in
  // the simulator reads led, and its NodeMCU marks only the module's LED.
  'esp8266 16 led',
};

/// Simulator boards whose ADC2 list differs from the catalogue, with why.
const knownAdc2Differences = {
  // Espressif's errata say the C3's ADC2 (GPIO 5) does not work on some
  // chip revisions. The simulator reads it as if it did.
  'esp32c3',
};

/// Simulator headers that leave out a supply pin the board has, which the
/// simulator still resolves by name.
const knownHeaderDifferences = {
  // AGND (pin 33) is ground. The simulator's header skips it, and its rail
  // names resolve AGND to ground.
  'pico_w AGND', 'pico2_w AGND',
};

Set<String> simUses(Board b, int gpio, {required bool simMarksPwm}) {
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
    // The simulator marks pwm only on the AVR and RP2 boards, and nothing
    // reads it. On the ESP boards every output pin has LEDC PWM.
    if (p.has(PinCap.pwm) && simMarksPwm) 'pwm',
    if (p.has(PinCap.reserved) || p.has(PinCap.radio)) 'reserved',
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
            if (e.gpio == null &&
                !knownHeaderDifferences.contains('${b.id} ${e.label}'))
              '${e.label} ${simKind(e)}',
        };
        expect(simOthers, ours);
        expect(spec.gpios, b.headerGpios);
      });

      test(
        'what each header GPIO is for, apart from the listed differences',
        () {
          final marksPwm = spec.uses.values.any(
            (u) => u.contains(sim.PinUse.pwm),
          );
          final differences = <String>{};
          for (final g in b.headerGpios) {
            final simSide = {for (final u in spec.usesOf(g)) u.name};
            final ours = simUses(b, g, simMarksPwm: marksPwm);
            for (final u in ours.difference(simSide)) {
              differences.add('${b.id} $g $u');
            }
            expect(
              simSide.difference(ours),
              isEmpty,
              reason: 'GPIO $g: the simulator has uses the catalogue lacks',
            );
          }
          expect(differences, {
            for (final d in knownDifferences)
              if (d.startsWith('${b.id} ')) d,
          });
        },
      );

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
        if (knownAdc2Differences.contains(b.id)) {
          expect(
            spec.adc2Pins,
            isNot(adc2),
            reason: 'a fixed difference leaves knownAdc2Differences',
          );
        } else {
          expect([...spec.adc2Pins]..sort(), adc2);
        }
      });
    });
  }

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
    expect(s.problems.map((p) => p.code), contains('adc2_with_wifi'));
  });
}
