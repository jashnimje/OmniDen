import 'dart:io';

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

/// The samples' circuits for the 3.3 V boards: each part on a supply it is
/// rated for, a level shifter or a divider where a 5 V part meets a 3.3 V
/// pin, and the sample still working through them.
void main() {
  const samples = '../omniden_app/assets/samples';
  if (!Directory(samples).existsSync()) {
    test(
      'samples',
      () {},
      skip: 'the app samples are not next to this package',
    );
    return;
  }
  String read(String path) => File('$samples/$path').readAsStringSync();

  /// [id]'s 3.3 V circuit, drawn on the ESP32, on [board] with [pins]
  /// moving its GPIOs.
  Simulation on(String id, String board, Map<int, int> pins) {
    final drawn = loadCircuit(read('$id/circuit.3v3.yaml')).orThrow;
    final c = board == 'esp32' ? drawn : retargetCircuit(drawn, board, pins)!;
    return Simulation(c, sketch: read('$id/$id.ino'));
  }

  Future<void> done(Simulation sim) async {
    expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
    expect([for (final p in sim.problems) p.code], isEmpty);
    await sim.dispose();
  }

  test('a level shifter carries I2C from 3.3 V pins to the 5 V LCD', () async {
    for (final (board, pins) in [
      ('esp32', {21: 21, 22: 22}),
      ('esp8266', {21: 4, 22: 5}),
      ('pico_w', {21: 4, 22: 5}),
    ]) {
      final sim = on('lcd_i2c', board, pins);
      sim.runFor(const Duration(milliseconds: 1500));
      final lines = sim.partState('lcd')['lines'] as List;
      expect(lines.first, startsWith('Hello, Omni Den'), reason: board);
      await done(sim);
    }
  });

  test('the shifter pulls each side low when the other is, and each side '
      'rests at its own supply', () async {
    final sim = Simulation.load('''
format: 1
board: esp32
parts:
  - {id: s, kind: level_shifter}
nets:
  - [board.3V3, s.lv]
  - [board.5V, s.hv]
  - [board.GND, s.gnd]
  - [board.IO21, s.lv1]
''');
    final lv = sim.wiring.netOf('s', 'lv1'), hv = sim.wiring.netOf('s', 'hv1');
    sim.runFor(const Duration(milliseconds: 1));
    expect(lv.voltage, closeTo(3.3, 0.05));
    expect(hv.voltage, closeTo(5.0, 0.05));
    sim.wiring.pins[21]!.setDrive(Drive.low);
    sim.runFor(const Duration(milliseconds: 1));
    expect(hv.level, isFalse);
    sim.wiring.pins[21]!.setDrive(Drive.floating);
    sim.runFor(const Duration(milliseconds: 1));
    expect(hv.voltage, closeTo(5.0, 0.05));
    expect(lv.voltage, closeTo(3.3, 0.05));
    await sim.dispose();
  });

  test('the divider brings the HC-SR04 echo down to 3.3 V and it still '
      'measures', () async {
    final sim = on('ultrasonic', 'esp32', const {});
    sim.runFor(const Duration(seconds: 3));
    expect(sim.serialText, contains('distance: 49.9'));
    await done(sim);
  });

  test('the DS18B20 on 3.3 V reads, on the Uno and the ESP32', () async {
    final uno = Simulation(
      loadCircuit(read('ds18b20/circuit.yaml')).orThrow,
      hex: read('ds18b20/uno.hex'),
    );
    uno.runFor(const Duration(seconds: 3));
    expect(uno.serialText, contains('DS18B20 sensors found: 1'));
    expect(uno.serialText, contains('temp: 21.50'));
    await uno.dispose();
    final sim = on('ds18b20', 'esp32', const {});
    sim.runFor(const Duration(seconds: 3));
    expect(sim.serialText, contains('temp: 21.50'));
    await done(sim);
  });

  test(
    'the relay switches its lamp through the NPN from a 3.3 V pin',
    () async {
      final sim = on('relay', 'esp32', const {});
      sim.runFor(const Duration(milliseconds: 500));
      expect(sim.partState('lamp')['on'], isFalse);
      sim.writeSerial('1');
      sim.runFor(const Duration(milliseconds: 200));
      expect(sim.serialText, contains('relay: 1'));
      expect(sim.partState('lamp')['on'], isTrue);
      await done(sim);
    },
  );

  test('the light sensor divider on 3.3 V reads within the ADC', () async {
    final sim = on('ldr_light', 'esp32', const {});
    sim.runFor(const Duration(milliseconds: 1500));
    await done(sim);
  });

  test('the ESP8266 deep sleep sample reads the battery through the '
      "board's A0 divider and wakes on its D0 to RST wire", () async {
    final sim = Simulation(
      loadCircuit(read('deep_sleep/circuit.esp8266.yaml')).orThrow,
      sketch: read('deep_sleep/deep_sleep.ino'),
    );
    sim.runFor(const Duration(seconds: 2));
    final m = RegExp(r'battery: ([0-9.]+)').firstMatch(sim.serialText)!;
    expect(double.parse(m.group(1)!), closeTo(3.8, 0.1));
    await done(sim);
  });
}
