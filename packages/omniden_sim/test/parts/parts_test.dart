import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

Simulation sim(String parts, String nets, {String board = 'uno'}) =>
    Simulation.load('format: 1\nboard: $board\nparts:\n$parts\nnets:\n$nets');

/// Drives [pin] high for [highUs] then low, every [periodUs], [count] times,
/// starting now.
void pulses(
  Simulation s,
  int gpio, {
  required double highUs,
  required double periodUs,
  int count = 10,
}) {
  final pin = s.wiring.pins[gpio]!;
  final t0 = s.clock.now;
  for (var i = 0; i < count; i++) {
    final start = t0 + (i * periodUs * nsPerUs).round();
    s.clock.at(start, () => pin.setDrive(Drive.high));
    s.clock.at(
      start + (highUs * nsPerUs).round(),
      () => pin.setDrive(Drive.low),
    );
  }
}

void main() {
  test('LED: off, on, and brightness from the current', () {
    final s = sim(
      '  - {id: r, kind: resistor, props: {ohms: 150}}\n  - {id: led, kind: led, props: {color: blue}}\n',
      '  - [board.D3, r.a]\n  - [r.b, led.anode]\n  - [led.cathode, board.GND]\n',
    );
    final led = s.part<LedModel>('led');
    expect(led.state['on'], isFalse);
    s.wiring.pins[3]!.setDrive(Drive.high);
    // Blue: knee 2.9 V, 15 Ohm. (5 - 2.9) / (150 + 25 + 15) = 11.05 mA.
    expect(led.current * 1000, closeTo(11.05, 0.01));
    s.runFor(const Duration(milliseconds: 25));
    expect(led.brightness, closeTo(11.05 / 20, 0.01));
    s.wiring.pins[3]!.setDrive(Drive.low);
    s.runFor(const Duration(milliseconds: 25));
    expect(led.brightness, 0);
  });

  test('RGB LED: common cathode and common anode', () {
    final cc = sim('''
  - {id: rgb, kind: rgb_led}
  - {id: rr, kind: resistor, props: {ohms: 220}}
''', '  - [board.D9, rr.a]\n  - [rr.b, rgb.r]\n  - [rgb.common, board.GND]\n');
    cc.wiring.pins[9]!.setDrive(Drive.high);
    cc.runFor(const Duration(milliseconds: 30));
    final m = cc.part<RgbLedModel>('rgb');
    expect(m.brightnessOf('r'), greaterThan(0.5));
    expect(m.brightnessOf('g'), 0);
    expect((m.state['color'] as String).substring(3), '0000');

    final ca = sim('''
  - {id: rgb, kind: rgb_led, props: {common: anode}}
  - {id: rb, kind: resistor, props: {ohms: 220}}
''', '  - [board.5V, rgb.common]\n  - [rgb.b, rb.a]\n  - [rb.b, board.D9]\n');
    final pin = ca.wiring.pins[9]!..setDrive(Drive.high);
    ca.runFor(const Duration(milliseconds: 30));
    expect(ca.part<RgbLedModel>('rgb').brightnessOf('b'), 0);
    pin.setDrive(Drive.low);
    ca.runFor(const Duration(milliseconds: 30));
    expect(ca.part<RgbLedModel>('rgb').brightnessOf('b'), greaterThan(0.3));
  });

  test('button: clean, and with contact bounce', () {
    final s = sim(
      '  - {id: btn, kind: button, props: {bounce_ms: 4}}\n',
      '  - [board.D2, btn.a]\n  - [btn.b, board.GND]\n',
    );
    final pin = s.wiring.pins[2]!..setDrive(Drive.pullUp);
    final levels = <bool?>[];
    pin.net.listen((n) => levels.add(n.level));
    s.part<ButtonModel>('btn').press();
    s.runFor(const Duration(milliseconds: 10));
    expect(pin.level, isFalse);
    expect(levels.length, greaterThan(4));
    expect(levels.last, isFalse);
    s.part<ButtonModel>('btn').release();
    s.runFor(const Duration(milliseconds: 10));
    expect(pin.level, isTrue);
    expect(s.part<ButtonModel>('btn').state, {
      'pressed': false,
      'closed': false,
    });
  });

  test('buzzer: tone frequency and duty from the pin, silent after', () {
    final s = sim(
      '  - {id: bz, kind: buzzer}\n',
      '  - [board.D8, bz.pos]\n  - [bz.neg, board.GND]\n',
    );
    pulses(s, 8, highUs: 500, periodUs: 1000, count: 50);
    s.runFor(const Duration(milliseconds: 20));
    final bz = s.part<BuzzerModel>('bz');
    expect(bz.sounding, isTrue);
    expect(bz.frequency, closeTo(1000, 1));
    expect(bz.state['duty'] as double, closeTo(0.5, 0.01));
    s.runFor(const Duration(milliseconds: 100));
    expect(bz.sounding, isFalse);
    expect(s.problems, isEmpty);
  });

  test('active buzzer sounds while its pin is high', () {
    final s = sim(
      '  - {id: bz, kind: buzzer, props: {type: active}}\n',
      '  - [board.D8, bz.pos]\n  - [bz.neg, board.GND]\n',
    );
    s.wiring.pins[8]!.setDrive(Drive.high);
    expect(s.part<BuzzerModel>('bz').frequency, 2300);
    s.wiring.pins[8]!.setDrive(Drive.low);
    expect(s.part<BuzzerModel>('bz').sounding, isFalse);
  });

  test('a magnetic buzzer on a pin is an inductive load', () {
    final s = sim(
      '  - {id: bz, kind: buzzer, props: {drive: magnetic}}\n',
      '  - [board.D8, bz.pos]\n  - [bz.neg, board.GND]\n',
    );
    expect(s.problems.map((p) => p.code), ['inductive_load']);
  });

  test('servo: angle from pulse width, turning at its speed', () {
    final s = sim(
      '  - {id: sv, kind: servo}\n',
      '  - [board.D5, sv.signal]\n  - [sv.vcc, board.5V]\n  - [sv.gnd, board.GND]\n',
    );
    final sv = s.part<ServoModel>('sv');
    expect(sv.angle, 90);
    pulses(s, 5, highUs: 544, periodUs: 20000, count: 20);
    s.runFor(const Duration(milliseconds: 60));
    // 90 degrees at 600 degrees a second takes 150 ms: still turning.
    expect(sv.targetAngle, 0);
    expect(sv.angle, inExclusiveRange(1, 89));
    s.runFor(const Duration(milliseconds: 300));
    expect(sv.angle, 0);
    pulses(s, 5, highUs: 1472, periodUs: 20000, count: 20);
    s.runFor(const Duration(milliseconds: 400));
    expect(sv.angle, closeTo(90, 0.1));
  });

  test('an unpowered servo does not move', () {
    final s = sim(
      '  - {id: sv, kind: servo}\n',
      '  - [board.D5, sv.signal]\n  - [sv.gnd, board.GND]\n',
    );
    pulses(s, 5, highUs: 2400, periodUs: 20000, count: 10);
    s.runFor(const Duration(milliseconds: 300));
    expect(s.part<ServoModel>('sv').angle, 90);
    expect(s.part<ServoModel>('sv').pulseUs, closeTo(2400, 0.1));
  });

  test('HC-SR04: echo high for the round trip after a 10 us trigger', () {
    final s = sim(
      '  - {id: hc, kind: hcsr04, props: {distance_cm: 100}}\n',
      '  - [hc.vcc, board.5V]\n  - [hc.gnd, board.GND]\n  - [hc.trig, board.D9]\n  - [hc.echo, board.D10]\n',
    );
    final echo = s.wiring.pins[10]!;
    int? rise, fall;
    echo.net.listen(
      (n) => n.level == true ? rise = s.clock.now : fall = s.clock.now,
    );
    pulses(s, 9, highUs: 5, periodUs: 100, count: 1);
    s.runFor(const Duration(milliseconds: 20));
    expect(rise, isNull, reason: 'a 5 us trigger is too short');
    pulses(s, 9, highUs: 10, periodUs: 100, count: 1);
    s.runFor(const Duration(milliseconds: 20));
    // 2 x 1 m / 343.42 m/s = 5824 us.
    expect((fall! - rise!) / nsPerUs, closeTo(5823.7, 1));
    s.control('hc', 'distance_cm', 500);
    pulses(s, 9, highUs: 10, periodUs: 100, count: 1);
    s.runFor(const Duration(milliseconds: 60));
    expect((fall! - rise!) / nsPerMs, closeTo(38, 0.01));
  });

  group('DHT22', () {
    test('its frame: humidity, temperature with sign, checksum', () {
      final s = sim(
        '  - {id: d, kind: dht22, props: {temperature: -10.1, humidity: 65.2}}\n',
        '  - [d.vcc, board.5V]\n  - [d.gnd, board.GND]\n  - [d.data, board.D2]\n',
      );
      final f = s.part<Dht22Model>('d').frame;
      expect(f.sublist(0, 4), [0x02, 0x8c, 0x80, 0x65]);
      expect(f[4], (0x02 + 0x8c + 0x80 + 0x65) & 0xff);
    });

    test(
      'answers a start pulse with 80 us low, 80 us high and 40 timed bits',
      () {
        final s = sim(
          '  - {id: d, kind: dht22, props: {temperature: 25, humidity: 40}}\n',
          '  - [d.vcc, board.5V]\n  - [d.gnd, board.GND]\n  - [d.data, board.D2]\n',
        );
        final pin = s.wiring.pins[2]!..setDrive(Drive.pullUp);
        final edges = <(int, bool?)>[];
        pin.net.listen((n) => edges.add((s.clock.now, n.level)));
        s.clock.after(1000, () => pin.setDrive(Drive.low));
        s.clock.after(1000 + 1100 * nsPerUs, () => pin.setDrive(Drive.pullUp));
        s.runFor(const Duration(milliseconds: 10));
        final after = edges.skip(2).toList();
        // 1 + 40 low pulses and the final one, each with its rise.
        expect(after.length, 84);
        int us(int i) => ((after[i + 1].$1 - after[i].$1) / nsPerUs).round();
        expect(us(0), 80);
        expect(us(1), 80);
        final bits = [for (var b = 0; b < 40; b++) us(3 + 2 * b) > 50 ? 1 : 0];
        final bytes = [
          for (var i = 0; i < 5; i++)
            bits.sublist(i * 8, i * 8 + 8).fold(0, (a, b) => a * 2 + b),
        ];
        expect(bytes, s.part<Dht22Model>('d').frame);
        expect({for (var b = 0; b < 40; b++) us(2 + 2 * b)}, {50});
      },
    );

    test('ignores a pulse too short to be a start', () {
      final s = sim(
        '  - {id: d, kind: dht22}\n',
        '  - [d.vcc, board.5V]\n  - [d.gnd, board.GND]\n  - [d.data, board.D2]\n',
      );
      final pin = s.wiring.pins[2]!..setDrive(Drive.pullUp);
      s.clock.after(0, () => pin.setDrive(Drive.low));
      s.clock.after(200 * nsPerUs, () => pin.setDrive(Drive.pullUp));
      s.runFor(const Duration(milliseconds: 10));
      expect(s.part<Dht22Model>('d').reads, 0);
    });
  });
}
