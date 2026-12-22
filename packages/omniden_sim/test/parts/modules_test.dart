/// The new parts on their pins, driven straight from the board's pin
/// drivers: the PIR, the relay module, the touch pad, the HC-05, the
/// 74HC595 and the strip, the transistor's hand sums, and the UART on pin
/// edges.
library;

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

Simulation sim(String parts, String nets, {String board = 'uno'}) =>
    Simulation.load('format: 1\nboard: $board\nparts:\n$parts\nnets:\n$nets');

const ms = Duration(milliseconds: 1);
Duration millis(int n) => Duration(milliseconds: n);

void main() {
  group('PIR', () {
    Simulation pir({String props = ''}) => sim(
      '  - {id: pir, kind: pir, props: {warmup_s: 1, delay_s: 2$props}}\n',
      '  - [board.5V, pir.vcc]\n  - [board.GND, pir.gnd]\n'
          '  - [board.D2, pir.out]\n',
    );

    test('holds the output low while it warms up', () {
      final s = pir();
      final m = s.part<PirModel>('pir');
      s.control('pir', 'motion', true);
      expect(m.warming, isTrue);
      expect(m.state['warm_left_s'], closeTo(1, 0.01));
      s.runFor(millis(500));
      expect(s.wiring.pins[2]!.level, isFalse);
      // Movement already there when it is ready sets it off at once.
      s.runFor(millis(600));
      expect(m.warming, isFalse);
      expect(s.wiring.pins[2]!.volts, closeTo(3.3, 0.01));
      expect(s.wiring.pins[2]!.level, isTrue);
    });

    test('repeat mode stays high while someone moves, then times out', () {
      final s = pir();
      s.runFor(millis(1100));
      s.control('pir', 'motion', true);
      s.runFor(millis(5000));
      expect(s.wiring.pins[2]!.level, isTrue);
      s.control('pir', 'motion', false);
      s.runFor(millis(1500));
      expect(s.wiring.pins[2]!.level, isTrue);
      s.runFor(millis(2600));
      expect(s.wiring.pins[2]!.level, isFalse);
      expect(s.partState('pir')['blocked'], isTrue);
      // The block time passes with nobody there.
      s.runFor(millis(2600));
      expect(s.partState('pir')['blocked'], isFalse);
      s.control('pir', 'motion', true);
      expect(s.wiring.pins[2]!.level, isTrue);
    });

    test('a new movement while high starts the time again', () {
      final s = pir();
      s.runFor(millis(1100));
      s.control('pir', 'motion', true);
      s.control('pir', 'motion', false);
      s.runFor(millis(1500));
      s.control('pir', 'motion', true);
      s.control('pir', 'motion', false);
      // 2 s from the second movement, not the first.
      s.runFor(millis(1000));
      expect(s.wiring.pins[2]!.level, isTrue);
      s.runFor(millis(1100));
      expect(s.wiring.pins[2]!.level, isFalse);
    });

    test('its 3.3 V output on a 3.3 V board needs no level shift', () {
      final s = sim(
        '  - {id: pir, kind: pir}\n',
        '  - [board.5V, pir.vcc]\n  - [board.GND, pir.gnd]\n'
            '  - [board.IO27, pir.out]\n',
        board: 'esp32',
      );
      expect(s.problems.where((p) => p.code == 'level_shift'), isEmpty);
      final t = sim(
        '  - {id: t, kind: ds18b20, props: {pullup: true}}\n',
        '  - [board.5V, t.vcc]\n  - [board.GND, t.gnd]\n'
            '  - [board.IO4, t.dq]\n',
        board: 'esp32',
      );
      expect(t.problems.where((p) => p.code == 'level_shift'), hasLength(1));
    });

    test('single mode falls after its time even while someone moves', () {
      final s = pir(props: ', trigger: single, block_s: 1');
      s.runFor(millis(1100));
      s.control('pir', 'motion', true);
      s.runFor(millis(1900));
      expect(s.wiring.pins[2]!.level, isTrue);
      s.runFor(millis(200));
      expect(s.wiring.pins[2]!.level, isFalse);
      // Blocked for a second, then still moving sets it off again.
      s.runFor(millis(800));
      expect(s.wiring.pins[2]!.level, isFalse);
      s.runFor(millis(300));
      expect(s.wiring.pins[2]!.level, isTrue);
      expect(s.part<PirModel>('pir').controlValues, {'motion': true});
    });

    test('an unpowered sensor never goes high', () {
      final s = sim(
        '  - {id: pir, kind: pir, props: {warmup_s: 0}}\n',
        '  - [board.D2, pir.out]\n',
      );
      s.control('pir', 'motion', true);
      s.runFor(millis(100));
      expect(s.part<PirModel>('pir').outputHigh, isFalse);
      expect(s.partState('pir')['powered'], isFalse);
    });

    test('a reset keeps the movement, and warms up again', () {
      final s = pir();
      s.runFor(millis(1100));
      s.control('pir', 'motion', true);
      s.reset();
      final m = s.part<PirModel>('pir');
      expect(m.motion, isTrue);
      expect(m.warming, isTrue);
      expect(() => s.control('pir', 'nope', 1), throwsArgumentError);
    });
  });

  group('NPN transistor', () {
    test('5 V through 1 kOhm gives about 4.3 mA of base current', () {
      final s = sim(
        '''
  - {id: q, kind: npn_transistor}
  - {id: rb, kind: resistor, props: {ohms: 1000}}
  - {id: rc, kind: resistor, props: {ohms: 1000}}
''',
        '''
  - [board.D8, rb.a]
  - [rb.b, q.base]
  - [board.5V, rc.a]
  - [rc.b, q.collector]
  - [q.emitter, board.GND]
''',
      );
      final q = s.part<NpnModel>('q');
      expect(q.state['mode'], 'cutoff');
      expect(q.state['ic_ma'], 0);
      s.wiring.pins[8]!.setDrive(Drive.high);
      // (5 - 0.65) / (1000 + 25 + 5) = 4.22 mA.
      expect(q.state['ib_ma'] as double, closeTo(4.22, 0.02));
      // 1 kOhm on the collector lets through at most 4.8 mA, far less
      // than 200 x 4.2 mA, so it saturates at 0.2 V.
      expect(q.state['mode'], 'saturated');
      expect(q.state['vce'] as double, closeTo(0.2, 0.01));
      expect(q.state['ic_ma'] as double, closeTo(4.8, 0.02));
      expect(q.state['vbe'] as double, closeTo(0.67, 0.02));
      s.wiring.pins[8]!.setDrive(Drive.low);
      expect(q.state['mode'], 'cutoff');
    });

    test('a 16 Ohm buzzer coil on 5 V saturates it', () {
      final s = sim(
        '''
  - {id: q, kind: npn_transistor}
  - {id: rb, kind: resistor, props: {ohms: 1000}}
  - {id: bz, kind: buzzer, props: {drive: magnetic}}
  - {id: d1, kind: diode, props: {model: 1n4148}}
''',
        '''
  - [board.D8, rb.a]
  - [rb.b, q.base]
  - [board.5V, bz.pos, d1.cathode]
  - [bz.neg, q.collector, d1.anode]
  - [q.emitter, board.GND]
''',
      );
      s.wiring.pins[8]!.setDrive(Drive.high);
      final q = s.part<NpnModel>('q');
      expect(q.state['mode'], 'saturated');
      // (5 - 0.2) / (16 + 1) = 282 mA from the supply, not the pin.
      expect(q.state['ic_ma'] as double, closeTo(282, 2));
      expect(s.problems.where((p) => p.code == 'inductive_load'), isEmpty);
      expect(s.problems.where((p) => p.code == 'pin_overcurrent'), isEmpty);
    });

    test('with too little base current it stays in its active range', () {
      final s = sim(
        '''
  - {id: q, kind: npn_transistor, props: {beta: 100}}
  - {id: rb, kind: resistor, props: {ohms: 470000}}
  - {id: rc, kind: resistor, props: {ohms: 100}}
''',
        '''
  - [board.5V, rb.a, rc.a]
  - [rb.b, q.base]
  - [rc.b, q.collector]
  - [q.emitter, board.GND]
''',
      );
      final q = s.part<NpnModel>('q');
      // (5 - 0.65) / 470 kOhm = 9.26 uA, times 100.
      expect(q.state['mode'], 'active');
      expect(q.state['ic_ma'] as double, closeTo(0.926, 0.01));
      expect(q.state['vce'] as double, closeTo(5 - 0.0926, 0.01));
    });

    test('less base drive moves it out of saturation, then off', () {
      final s = sim(
        '''
  - {id: q, kind: npn_transistor, props: {beta: 100}}
  - {id: rb, kind: resistor, props: {ohms: 1000}}
  - {id: rc, kind: resistor, props: {ohms: 100}}
''',
        '''
  - [board.D8, rb.a]
  - [rb.b, q.base]
  - [board.5V, rc.a]
  - [rc.b, q.collector]
  - [q.emitter, board.GND]
''',
      );
      final q = s.part<NpnModel>('q');
      s.wiring.pins[8]!.setDrive(Drive.high);
      expect(q.state['mode'], 'saturated');
      // 1 MOhm leaves 4.35 uA, times 100 is 0.435 mA: active.
      s.setProp('rb', 'ohms', 1000000);
      expect(q.state['mode'], 'active');
      expect(q.state['ic_ma'] as double, closeTo(0.435, 0.005));
      s.wiring.pins[8]!.setDrive(Drive.low);
      expect(q.state['mode'], 'cutoff');
    });

    test('more collector current than it is rated for is a danger', () {
      final s = sim(
        '''
  - {id: q, kind: npn_transistor, props: {max_ma: 100}}
  - {id: rb, kind: resistor, props: {ohms: 470}}
  - {id: rc, kind: resistor, props: {ohms: 20}}
''',
        '''
  - [board.D8, rb.a]
  - [rb.b, q.base]
  - [board.5V, rc.a]
  - [rc.b, q.collector]
  - [q.emitter, board.GND]
''',
      );
      s.wiring.pins[8]!.setDrive(Drive.high);
      final p = s.problems.singleWhere(
        (p) => p.code == 'transistor_overcurrent',
      );
      expect(p.severity, Severity.danger);
      expect(p.where, ['q']);
    });
  });

  group('relay module', () {
    Simulation module({String props = '', String vcc = '5V'}) => sim(
      '''
  - {id: k, kind: relay_module$props}
  - {id: r, kind: resistor, props: {ohms: 1000}}
  - {id: led, kind: led}
''',
      '''
  - [board.$vcc, k.vcc, k.com]
  - [board.GND, k.gnd, led.cathode]
  - [board.D7, k.in]
  - [k.no, r.a]
  - [r.b, led.anode]
''',
    );

    test('IN low lights its LED and pulls the contact in 10 ms later', () {
      final s = module();
      final k = s.part<RelayModuleModel>('k');
      final pin = s.wiring.pins[7]!..setDrive(Drive.high);
      expect(k.state['led'], isFalse);
      expect(k.state['coil_ma'] as double, closeTo(0, 0.01));
      pin.setDrive(Drive.low);
      // About 2 mA from the pin: (5 - 2.9) / (1000 + 10 + 25).
      expect(k.inputAmps * 1000, closeTo(2.03, 0.05));
      expect(k.state['led'], isTrue);
      expect(k.state['coil_ma'] as double, closeTo(71.4, 0.2));
      expect(k.energized, isFalse);
      s.runFor(millis(11));
      expect(k.energized, isTrue);
      expect(s.part<LedModel>('led').current, greaterThan(0.002));
      pin.setDrive(Drive.high);
      s.runFor(millis(6));
      expect(k.energized, isFalse);
      // Its own transistor and flyback diode protect the pin.
      expect(s.problems.where((p) => p.severity == Severity.danger), isEmpty);
    });

    test('a high-trigger module switches on while IN is high', () {
      final s = module(props: ', props: {trigger: high}');
      final k = s.part<RelayModuleModel>('k');
      s.wiring.pins[7]!.setDrive(Drive.low);
      s.runFor(millis(20));
      expect(k.energized, isFalse);
      s.wiring.pins[7]!.setDrive(Drive.high);
      s.runFor(millis(20));
      expect(k.energized, isTrue);
      expect(k.state['in_ma'] as double, greaterThan(1));
    });

    test('on a 3.3 V supply the coil never pulls in', () {
      final s = module(vcc: '3V3');
      s.wiring.pins[7]!.setDrive(Drive.low);
      s.runFor(millis(20));
      expect(s.part<RelayModuleModel>('k').energized, isFalse);
      expect(s.problems.any((p) => p.code == 'needs_5v'), isTrue);
    });
  });

  test('touch pad: a finger and its pressure', () {
    final s = sim(
      '  - {id: pad, kind: touch_pad}\n',
      '  - [board.D4, pad.pad]\n',
    );
    final pad = s.part<TouchPadModel>('pad');
    expect(pad.touch, 0);
    s.control('pad', 'touched', true);
    expect(pad.touch, 1);
    s.control('pad', 'strength', 0.4);
    expect(pad.touch, 0.4);
    expect(pad.state, {'touched': true, 'strength': 0.4, 'touch': 0.4});
    s.reset();
    expect(s.part<TouchPadModel>('pad').touch, 0.4);
    expect(() => s.control('pad', 'loud', true), throwsArgumentError);
  });

  test('knob on an ESP32\'s 3.3 V spans 0 to 3.3 V at the wiper', () {
    final s = sim(
      '  - {id: pot, kind: knob}\n',
      '  - [board.3V3, pot.a]\n  - [pot.wiper, board.IO34]\n'
          '  - [pot.b, board.GND]\n',
      board: 'esp32',
    );
    s.control('pot', 'position', 0);
    expect(s.partState('pot')['wiper_volts'] as double, closeTo(3.3, 0.001));
    s.control('pot', 'position', 1);
    expect(s.partState('pot')['wiper_volts'] as double, closeTo(0, 0.001));
    s.control('pot', 'position', 0.5);
    expect(s.wiring.pins[34]!.volts, closeTo(1.65, 0.001));
    expect(s.problems.where((p) => p.severity == Severity.danger), isEmpty);
  });

  group('pin UART', () {
    test('a byte sent on one pin arrives on another at the same baud', () {
      final s = sim('', '  - [board.D2, board.D3]\n');
      final clock = s.clock;
      final tx = s.wiring.pins[2]!..setDrive(Drive.high);
      final got = <int>[];
      final rx = PinUartRx(clock, s.wiring.pins[3]!.net, got.add, baud: 9600);
      final uart = PinUartTx(
        clock,
        (high) => tx.setDrive(high ? Drive.high : Drive.low),
        baud: 9600,
      );
      for (final b in 'Hi!'.codeUnits) {
        uart.write(b);
      }
      expect(uart.pending, 3);
      s.runFor(millis(4));
      expect(got, 'Hi!'.codeUnits);
      expect(uart.pending, 0);
      rx.stop();
      uart.write(0x41);
      s.runFor(millis(2));
      expect(got.length, 3);
    });

    test('a frame with a low stop bit is dropped', () {
      final s = sim('', '  - [board.D2, board.D3]\n');
      final pin = s.wiring.pins[2]!..setDrive(Drive.high);
      final got = <int>[];
      final rx = PinUartRx(s.clock, s.wiring.pins[3]!.net, got.add);
      pin.setDrive(Drive.low);
      s.runFor(millis(2));
      expect(got, isEmpty);
      expect(rx.framingErrors, 1);
    });
  });

  group('HC-05', () {
    Simulation hc05({String props = ''}) =>
        sim('  - {id: bt, kind: hc05$props}\n', '''
  - [board.5V, bt.vcc]
  - [board.GND, bt.gnd]
  - [bt.txd, board.D10]
  - [board.D11, bt.rxd]
  - [bt.state, board.D12]
''');

    /// The board's side: a UART on D11 to the module, one on D10 from it.
    (PinUartTx, List<int>) uart(Simulation s, int baud) {
      final out = s.wiring.pins[11]!..setDrive(Drive.high);
      final got = <int>[];
      PinUartRx(s.clock, s.wiring.pins[10]!.net, got.add, baud: baud);
      return (
        PinUartTx(
          s.clock,
          (h) => out.setDrive(h ? Drive.high : Drive.low),
          baud: baud,
        ),
        got,
      );
    }

    test('data mode: the board and the phone talk once it connects', () {
      final s = hc05();
      final bt = s.part<Hc05Model>('bt');
      final (tx, got) = uart(s, 9600);
      expect(s.wiring.pins[12]!.level, isFalse);
      // Nothing reaches a phone that is not connected.
      tx.write(0x78);
      s.runFor(millis(3));
      expect(bt.received.toString(), isEmpty);
      s.control('bt', 'connected', true);
      expect(bt.connected, isTrue);
      expect(s.wiring.pins[12]!.level, isTrue);
      for (final c in 'ping'.codeUnits) {
        tx.write(c);
      }
      s.runFor(millis(6));
      expect(bt.state['received'], 'ping');
      s.control('bt', 'send', 'on\n');
      s.runFor(millis(5));
      expect(String.fromCharCodes(got), 'on\n');
      expect(bt.state['sent'], 'on\n');
      expect(bt.state['mode'], 'data');
      expect(bt.baud, 9600);
      s.control('bt', 'connected', false);
      expect(s.wiring.pins[12]!.level, isFalse);
      // A 5 V pin on its 3.3 V RXD is a danger.
      expect(s.problems.any((p) => p.code == 'part_overvoltage'), isTrue);
    });

    test('a phone that sends connects first', () {
      final s = hc05();
      final (_, got) = uart(s, 9600);
      s.control('bt', 'send', 'x');
      s.runFor(millis(2));
      expect(s.part<Hc05Model>('bt').connected, isTrue);
      expect(got, [0x78]);
    });

    test('AT mode answers each command as the module does', () {
      final s = hc05(props: ', props: {mode: at, name: Den}');
      final bt = s.part<Hc05Model>('bt');
      expect(bt.atMode, isTrue);
      expect(bt.baud, 38400);
      expect(bt.atAnswer('AT'), ['OK']);
      expect(bt.atAnswer('AT+NAME?'), ['+NAME:Den', 'OK']);
      expect(bt.atAnswer('AT+NAME=Lamp'), ['OK']);
      expect(bt.atAnswer('at+name?'), ['+NAME:Lamp', 'OK']);
      expect(bt.atAnswer('AT+UART?'), ['+UART:9600,0,0', 'OK']);
      expect(bt.atAnswer('AT+UART=7,0,0'), ['ERROR:(1C)']);
      expect(bt.atAnswer('AT+UART=115200,0,0'), ['OK']);
      expect(bt.atAnswer('AT+UART?'), ['+UART:115200,0,0', 'OK']);
      expect(bt.atAnswer('AT+PSWD?'), ['+PSWD:1234', 'OK']);
      expect(bt.atAnswer('AT+VERSION?'), ['+VERSION:2.0-20100601', 'OK']);
      expect(bt.atAnswer('AT+ROLE=1'), ['OK']);
      expect(bt.atAnswer('AT+ROLE?'), ['+ROLE:1', 'OK']);
      expect(bt.atAnswer('AT+ROLE=7'), ['ERROR:(0)']);
      expect(bt.atAnswer('AT+ADDR?').first, startsWith('+ADDR:98d3:31:'));
      expect(bt.atAnswer('HELLO'), ['ERROR:(0)']);
      expect(bt.atAnswer('AT+FOO'), ['ERROR:(0)']);
      // A phone cannot connect while it is in AT mode.
      s.control('bt', 'connected', true);
      expect(bt.connected, isFalse);
      expect(bt.atAnswer('AT+RESET'), ['OK']);
      expect(bt.atMode, isFalse);
      expect(bt.baud, 115200);
    });

    test('AT mode on the pins, CR LF on each line', () {
      final s = hc05(props: ', props: {mode: at}');
      final (tx, got) = uart(s, 38400);
      for (final c in 'AT\r\n'.codeUnits) {
        tx.write(c);
      }
      s.runFor(millis(3));
      expect(String.fromCharCodes(got), 'OK\r\n');
      // No answer until the line ends, and none to a bare CR LF.
      got.clear();
      for (final c in 'AT\r\n\r\nAT'.codeUnits) {
        tx.write(c);
      }
      s.runFor(millis(5));
      expect(String.fromCharCodes(got), 'OK\r\n');
    });

    test('EN wired high at power-on is AT mode too', () {
      final s = sim(
        '  - {id: bt, kind: hc05}\n',
        '  - [board.5V, bt.vcc]\n  - [board.GND, bt.gnd]\n'
            '  - [bt.en, board.3V3]\n',
      );
      expect(s.part<Hc05Model>('bt').atMode, isTrue);
    });

    test('losing power drops the phone and lets go of TXD', () {
      final s = sim(
        '''
  - {id: bt, kind: hc05}
  - {id: sw, kind: button}
''',
        '''
  - [board.5V, sw.a]
  - [sw.b, bt.vcc]
  - [board.GND, bt.gnd]
  - [bt.txd, board.D10]
''',
      );
      final bt = s.part<Hc05Model>('bt');
      s.control('sw', 'pressed', true);
      expect(bt.state['powered'], isTrue);
      expect(s.wiring.pins[10]!.level, isTrue);
      s.control('bt', 'connected', true);
      s.control('sw', 'pressed', false);
      expect(bt.connected, isFalse);
      expect(s.wiring.pins[10]!.net.floating, isTrue);
    });

    test('unpowered, it sends nothing and the phone cannot connect', () {
      final s = sim('  - {id: bt, kind: hc05}\n', '  - [bt.txd, board.D10]\n');
      final bt = s.part<Hc05Model>('bt');
      s.control('bt', 'connected', true);
      bt.phoneSend('hi');
      expect(bt.connected, isFalse);
      expect(bt.state['powered'], isFalse);
      expect(bt.controlValues, {'connected': false});
      expect(() => s.control('bt', 'send', 3), throwsArgumentError);
    });
  });

  group('74HC595', () {
    const wiring = '''
  - [board.5V, sr.vcc, sr.srclr]
  - [board.GND, sr.gnd]
  - [board.D2, sr.ser]
  - [board.D3, sr.srclk]
  - [board.D4, sr.rclk]
  - [board.D5, sr.oe]
''';

    void shiftOut(Simulation s, int byte) {
      for (var i = 7; i >= 0; i--) {
        s.wiring.pins[2]!.setDrive(
          (byte >> i) & 1 == 1 ? Drive.high : Drive.low,
        );
        s.wiring.pins[3]!.setDrive(Drive.high);
        s.wiring.pins[3]!.setDrive(Drive.low);
      }
      s.wiring.pins[4]!.setDrive(Drive.low);
      s.wiring.pins[4]!.setDrive(Drive.high);
    }

    test('shifts on SRCLK, latches on RCLK, floats with OE high', () {
      final s = sim('  - {id: sr, kind: shift_register_74hc595}\n', wiring);
      for (final p in [2, 3, 4, 5]) {
        s.wiring.pins[p]!.setDrive(Drive.low);
      }
      final sr = s.part<ShiftRegisterModel>('sr');
      shiftOut(s, 0x81);
      expect(sr.pattern, '10000001');
      expect(sr.state['outputs'], [
        true,
        false,
        false,
        false,
        false,
        false,
        false,
        true,
      ]);
      expect(s.wiring.netOf('sr', 'q7s').level, isTrue);
      s.wiring.pins[5]!.setDrive(Drive.high);
      expect(s.wiring.netOf('sr', 'q0').floating, isTrue);
      expect(sr.state['enabled'], isFalse);
      s.wiring.pins[5]!.setDrive(Drive.low);
      expect(s.wiring.netOf('sr', 'q0').level, isTrue);
      expect(sr.onSpi, isFalse);
      expect(s.problems.where((p) => p.code == 'floating_chip_input'), isEmpty);
    });

    test('SRCLR low clears the shift stages, not the latch', () {
      final s = sim('  - {id: sr, kind: shift_register_74hc595}\n', '''
  - [board.5V, sr.vcc]
  - [board.GND, sr.gnd, sr.oe]
  - [board.D2, sr.ser]
  - [board.D3, sr.srclk]
  - [board.D4, sr.rclk]
  - [board.D6, sr.srclr]
''');
      for (final p in [2, 3, 4]) {
        s.wiring.pins[p]!.setDrive(Drive.low);
      }
      s.wiring.pins[6]!.setDrive(Drive.high);
      final sr = s.part<ShiftRegisterModel>('sr');
      shiftOut(s, 0xff);
      s.wiring.pins[6]!.setDrive(Drive.low);
      expect(sr.shift, 0);
      expect(sr.latch, 0xff);
      // Cleared, it shifts nothing in.
      s.wiring.pins[3]!.setDrive(Drive.high);
      expect(sr.shift, 0);
    });

    test('unwired OE and SRCLR are flagged; no power, no outputs', () {
      final s = sim(
        '  - {id: sr, kind: shift_register_74hc595}\n',
        '  - [board.D3, sr.srclk]\n',
      );
      expect(
        s.problems.where((p) => p.code == 'floating_chip_input').length,
        2,
      );
      s.wiring.pins[3]!.setDrive(Drive.high);
      final sr = s.part<ShiftRegisterModel>('sr');
      expect(sr.shift, 0);
      expect(sr.state['powered'], isFalse);
      expect(s.wiring.netOf('sr', 'q0').floating, isTrue);
    });

    test('too much current on one output, and through VCC', () {
      final parts = StringBuffer(
        '  - {id: sr, kind: shift_register_74hc595}\n',
      );
      final nets = StringBuffer(wiring);
      for (var i = 0; i < 8; i++) {
        parts.writeln(
          '  - {id: r$i, kind: resistor, props: {ohms: ${i == 0 ? 60 : 300}}}',
        );
        nets.writeln('  - [sr.q$i, r$i.a]');
        nets.writeln('  - [r$i.b, board.GND]');
      }
      final s = sim(parts.toString(), nets.toString());
      for (final p in [2, 3, 4, 5]) {
        s.wiring.pins[p]!.setDrive(Drive.low);
      }
      shiftOut(s, 0xff);
      final sr = s.part<ShiftRegisterModel>('sr');
      // 5 V over 110 Ohm is 45 mA on Q0, and the eight add to 147 mA.
      expect(sr.outputAmps.first * 1000, closeTo(45.5, 0.5));
      final one = s.problems.singleWhere((p) => p.code == 'chip_overcurrent');
      expect(one.where, ['sr.q0']);
      expect(one.severity, Severity.danger);
      final all = s.problems.singleWhere(
        (p) => p.code == 'chip_supply_overcurrent',
      );
      expect(all.message, contains('VCC'));
    });
  });

  test('SPI: a listener hears every byte, the selected device answers', () {
    final bus = SpiBus();
    final heard = <int>[];
    bus
      ..attach(_Listener(heard))
      ..attach(_Selected());
    expect(bus.transfer(0x12), 0x55);
    expect(heard, [0x12]);
  });

  group('LED strip', () {
    test('the interpreter\'s bytes set the colours and the current', () {
      final s = sim(
        '  - {id: strip, kind: led_strip, props: {count: 2}}\n',
        '  - [board.5V, strip.vcc]\n  - [board.GND, strip.gnd]\n'
            '  - [board.D6, strip.din]\n',
      );
      final strip = s.part<LedStripModel>('strip');
      expect(strip.state['current_ma'] as double, closeTo(2, 0.01));
      strip.receive([0, 255, 0, 255, 255, 255, 9]);
      expect(strip.state['colors'], ['#ff0000', '#ffffff']);
      expect(strip.state['current_ma'] as double, closeTo(82, 0.1));
      // Many lit LEDs are the strip working, not a short.
      expect(s.problems.where((p) => p.code == 'short'), isEmpty);
    });

    test('unpowered it shows nothing; a 5 V strip on 3.3 V data warns', () {
      final s = sim(
        '  - {id: strip, kind: led_strip}\n',
        '  - [board.GND, strip.gnd]\n  - [board.IO4, strip.din]\n',
        board: 'esp32',
      );
      s.part<LedStripModel>('strip').receive([1, 2, 3]);
      expect(s.part<LedStripModel>('strip').frames, 0);
      final e = sim(
        '  - {id: strip, kind: led_strip}\n',
        '  - [board.5V, strip.vcc]\n  - [board.GND, strip.gnd]\n'
            '  - [board.IO4, strip.din]\n',
        board: 'esp32',
      );
      final p = e.problems.singleWhere((p) => p.code == 'level_shift');
      expect(p.severity, Severity.warning);
    });

    test('a long low on the data line latches the bits so far', () {
      final s = sim(
        '  - {id: strip, kind: led_strip, props: {count: 1}}\n',
        '  - [board.5V, strip.vcc]\n  - [board.GND, strip.gnd]\n'
            '  - [board.D6, strip.din]\n',
      );
      final pin = s.wiring.pins[6]!..setDrive(Drive.low);
      void bit(bool one) {
        pin.setDrive(Drive.high);
        s.runFor(Duration(microseconds: one ? 1 : 0));
        pin.setDrive(Drive.low);
        s.runFor(const Duration(microseconds: 1));
      }

      for (final b in [0x10, 0x20, 0x30]) {
        for (var i = 7; i >= 0; i--) {
          bit((b >> i) & 1 == 1);
        }
      }
      s.runFor(const Duration(microseconds: 30));
      final strip = s.part<LedStripModel>('strip');
      expect(strip.frames, 0);
      s.runFor(const Duration(microseconds: 100));
      expect(strip.frames, 1);
      expect(strip.color(0), '#201030');
    });
  });

  test('every new kind has a footprint and the circuit format reads it', () {
    for (final k in moduleKinds) {
      final fp = footprintOf(k);
      expect(fp.offsets.length, k.pins.length, reason: k.id);
      // A DIP chip's body runs the length of one of its two rows.
      final row = fp.dip ? k.pins.length ~/ 2 : k.pins.length;
      expect(fp.along, greaterThanOrEqualTo(row), reason: k.id);
      expect(partKindById[k.id], same(k));
    }
    expect(offBoardKinds, containsAll(['relay_module', 'led_strip']));
  });
}

class _Listener implements SpiListener {
  _Listener(this.heard);
  final List<int> heard;

  @override
  bool get spiSelected => false;

  @override
  int spiTransfer(int mosi) {
    heard.add(mosi);
    return 0;
  }
}

class _Selected implements SpiDevice {
  @override
  bool get spiSelected => true;

  @override
  int spiTransfer(int mosi) => 0x55;
}
