import 'package:omniden_sim/src/boards/boards.dart';
import 'package:omniden_sim/src/electrical/network.dart';
import 'package:test/test.dart';

void main() {
  group('the nodal solve against hand calculations', () {
    late Network net;
    late Net v5, gnd;

    setUp(() {
      net = Network();
      v5 = net.addNet('5V', rail: Rail.fiveVolt, railVolts: 5);
      gnd = net.addNet('GND', rail: Rail.ground);
    });

    test('5 V through 470 Ohm into a red LED at 2.0 V is 6.4 mA', () {
      final mid = net.addNet('mid');
      final r = net.addElement(Resistor('r1', v5, mid, 470));
      final led = net.addElement(
        Diode('led1', mid, gnd, forwardVolts: 2.0, seriesOhms: 0),
      );
      net.build();
      // (5 - 2.0) / 470 = 6.383 mA
      expect(led.current * 1000, closeTo(6.383, 0.005));
      expect(r.current, closeTo(led.current, 1e-9));
      expect(mid.voltage, closeTo(2.0, 0.001));
    });

    test('a 10k and 10k divider gives half the supply', () {
      final mid = net.addNet('mid');
      net.addElement(Resistor('r1', v5, mid, 10000));
      net.addElement(Resistor('r2', mid, gnd, 10000));
      net.build();
      expect(mid.voltage, closeTo(2.5, 1e-6));
      expect(mid.floating, isFalse);
    });

    test('a loaded divider: 10k over 10k parallel 10k', () {
      final mid = net.addNet('mid');
      net.addElement(Resistor('r1', v5, mid, 10000));
      net.addElement(Resistor('r2', mid, gnd, 10000));
      net.addElement(Resistor('load', mid, gnd, 10000));
      net.build();
      // 5 * 5k / 15k = 1.667 V
      expect(mid.voltage, closeTo(5 / 3, 1e-6));
    });

    test('a pin behind 25 Ohm into a red LED with no resistor', () {
      final pin = net.addNet('D9');
      final d = net.addDriver(pin, 'board.D9');
      final led = net.addElement(
        Diode('led1', pin, gnd, forwardVolts: 1.8, seriesOhms: 10),
      );
      net.build();
      expect(led.current, 0);
      d.set(5, 25);
      // (5 - 1.8) / (25 + 10) = 91.4 mA
      expect(led.current * 1000, closeTo(91.43, 0.05));
      expect(d.current, closeTo(led.current, 1e-9));
      d.set(0, 25);
      expect(led.current, 0);
    });

    test('a reverse LED does not conduct', () {
      final pin = net.addNet('D9');
      final d = net.addDriver(pin, 'board.D9');
      final mid = net.addNet('mid');
      net.addElement(Resistor('r', pin, mid, 220));
      final led = net.addElement(
        Diode('led1', gnd, mid, forwardVolts: 1.8, seriesOhms: 10),
      );
      net.build();
      d.set(5, 25);
      expect(led.current, 0);
      expect(mid.voltage, closeTo(5, 0.001));
    });

    test('an input with nothing on it floats', () {
      final pin = net.addNet('D2');
      net.addDriver(pin, 'board.D2');
      net.build();
      expect(pin.floating, isTrue);
      expect(pin.level, isNull);
    });

    test('a pull-up reads high, a closed switch to ground reads low', () {
      final pin = net.addNet('D2');
      final d = net.addDriver(pin, 'board.D2');
      final sw = net.addElement(Switch('btn', pin, gnd));
      net.build();
      d.set(5, 35000, strong: false);
      expect(pin.level, isTrue);
      final seen = <bool?>[];
      pin.listen((n) => seen.add(n.level));
      sw.closed = true;
      expect(pin.level, isFalse);
      expect(pin.voltage, lessThan(0.001));
      sw.closed = false;
      expect(pin.level, isTrue);
      expect(seen, [false, true]);
    });

    test('a solve seen before is reused', () {
      final pin = net.addNet('D9');
      final d = net.addDriver(pin, 'board.D9');
      final mid = net.addNet('mid');
      net.addElement(Resistor('r', pin, mid, 220));
      net.addElement(Diode('led', mid, gnd, forwardVolts: 1.8, seriesOhms: 10));
      net.build();
      for (var i = 0; i < 10; i++) {
        d.set(5, 25);
        d.set(0, 25);
      }
      expect(net.reused, greaterThanOrEqualTo(18));
    });
  });
}
