/// The solver's NPN transistor against hand sums, and the supply load the
/// short check leaves alone.
library;

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

Simulation sim(String parts, String nets) =>
    Simulation.load('format: 1\nboard: uno\nparts:\n$parts\nnets:\n$nets');

void main() {
  test('an emitter follower: the emitter sits one diode drop below 3.3 V', () {
    final s = sim(
      '''
  - {id: q, kind: npn_transistor}
  - {id: re, kind: resistor, props: {ohms: 1000}}
  - {id: rc, kind: resistor, props: {ohms: 100}}
''',
      '''
  - [board.3V3, q.base]
  - [board.5V, rc.a]
  - [rc.b, q.collector]
  - [q.emitter, re.a]
  - [re.b, board.GND]
''',
    );
    final q = s.part<NpnModel>('q');
    expect(q.state['mode'], 'active');
    // Ve = 3.3 - 0.65 - 5 Ohm x Ib, and Ie = 201 x Ib = Ve / 1000 Ohm, so
    // 5 x Ib = Ve / 40200 and Ve = 2.65 / (1 + 1 / 40200) = 2.6499 V.
    final ve = s.wiring.netOf('q', 'emitter').voltage;
    expect(ve, closeTo(2.6499, 0.0002));
    expect(
      q.state['ic_ma'] as double,
      closeTo(ve / 1000 * 200 / 201 * 1000, 0.01),
    );
  });

  test('switching the base again reuses the cached solve and its mode', () {
    final s = sim(
      '''
  - {id: q, kind: npn_transistor}
  - {id: rb, kind: resistor, props: {ohms: 2200}}
  - {id: led, kind: led}
  - {id: rl, kind: resistor, props: {ohms: 150}}
''',
      '''
  - [board.D3, rb.a]
  - [rb.b, q.base]
  - [board.5V, rl.a]
  - [rl.b, led.anode]
  - [led.cathode, q.collector]
  - [q.emitter, board.GND]
''',
    );
    final pin = s.wiring.pins[3]!;
    final q = s.part<NpnModel>('q');
    final led = s.part<LedModel>('led');
    for (var i = 0; i < 3; i++) {
      pin.setDrive(Drive.high);
      expect(q.state['mode'], 'saturated');
      // (5 - 1.8 - 0.2) / (150 + 10 + 1) = 18.6 mA.
      expect(led.current * 1000, closeTo(18.6, 0.1));
      pin.setDrive(Drive.low);
      expect(q.state['mode'], 'cutoff');
      expect(led.current, closeTo(0, 1e-6));
    }
    expect(s.wiring.network.reused, greaterThan(0));
  });

  test('a load across the supply is no short', () {
    final net = Network();
    final a = net.addNet('a', rail: Rail.fiveVolt, railVolts: 5);
    final b = net.addNet('b', rail: Rail.ground);
    final load = net.addElement(Load('strip', a, b, 5));
    net.build();
    expect(load.current, closeTo(1, 1e-9));
    load.ohms = 10;
    expect(load.current, closeTo(0.5, 1e-9));
    load.ohms = 10;
    final sig = StringBuffer();
    load.signature(sig);
    expect(sig.toString(), '10.0,');
    expect(load.pathConductance(a, b), 0.1);
    expect(load.state, isNull);
  });
}
