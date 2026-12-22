/// What each lesson scene shows, worked out from the simulator: the DC
/// solver for the circuit ideas, the board maps for pins and the ADC, the
/// simulator's own button for bounce, and the protocol timings the part
/// models use. `scenes.dart` reads the lines and calls [buildLessonSceneModel].
library;

import 'dart:math' as math;

import 'package:omniden_sim/omniden_sim.dart';

part 'scene_models_more.dart';

/// A scene's values by name, as text, read the way each needs.
class LessonSceneArgs {
  const LessonSceneArgs(this.raw);

  final Map<String, String> raw;

  double number(String name, [double fallback = 0]) =>
      (parseSi(raw[name] ?? '') ?? fallback).toDouble();

  bool flag(String name) => const {'yes', 'true'}.contains(raw[name]);

  String text(String name, [String fallback = '']) => raw[name] ?? fallback;

  List<String> pins(String name) => [
    for (final p in (raw[name] ?? '').split(RegExp(r'\s+')))
      if (p.isNotEmpty) p,
  ];
}

/// [ma] milliamps in the words a meter shows: `6.4 mA`, `0.25 mA`.
String milliamps(double ma) {
  final a = ma.abs();
  if (a < 0.01) return '0 mA';
  if (a < 1) return '${ma.toStringAsFixed(2)} mA';
  if (a < 100) return '${ma.toStringAsFixed(1)} mA';
  return '${ma.toStringAsFixed(0)} mA';
}

/// [v] volts as a meter shows them: `3.30 V`, `12.0 V`.
String voltsText(double v) =>
    v.abs() >= 10 ? '${v.toStringAsFixed(1)} V' : '${v.toStringAsFixed(2)} V';

String ohmsText(double ohms) => formatSi(
  ohms,
  'Ohm',
).replaceAll('kOhm', 'k Ohm').replaceAll('MOhm', 'M Ohm');

/// A time in the unit that reads best: `104 us`, `1.17 ms`, `2.5 s`.
String timeText(double seconds) {
  final s = seconds.abs();
  if (s >= 3600 * 48) return '${(seconds / 86400).toStringAsFixed(1)} days';
  if (s >= 3600) return '${(seconds / 3600).toStringAsFixed(1)} hours';
  if (s >= 1) return '${_trim(seconds, 2)} s';
  if (s >= 1e-3) return '${_trim(seconds * 1e3, 2)} ms';
  return '${_trim(seconds * 1e6, 1)} us';
}

String _trim(double v, int digits) {
  final s = v.toStringAsFixed(v.abs() >= 100 ? 0 : digits);
  return s.contains('.')
      ? s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
      : s;
}

Map<String, Object?> _readout(String label, String text, {String? tone}) => {
  'label': label,
  'text': text,
  'tone': ?tone,
};

/// How fast the dots of current move, 0 to 1: a log scale from 10 uA to
/// 100 mA, so both a pull-up's trickle and an LED's current show.
double flowOf(double amps) {
  final a = amps.abs();
  if (a < 1e-6) return 0;
  return ((math.log(a) / math.ln10 + 5) / 4).clamp(0.05, 1.0);
}

/// A small circuit on the simulator's own solver.
class _Dc {
  final net = Network();
  late final Net gnd = net.addNet('GND', rail: Rail.ground);

  Net supply(String name, double volts) =>
      net.addNet(name, rail: Rail.fiveVolt, railVolts: volts);
  Net node(String name) => net.addNet(name);
  Resistor resistor(String id, Net a, Net b, double ohms) =>
      net.addElement(Resistor(id, a, b, math.max(ohms, 0.01)));
  Switch contact(String id, Net a, Net b) => net.addElement(Switch(id, a, b));
  Diode led(String id, Net anode, Net cathode, String colour) {
    final (vf, rs) = ledColours[colour] ?? ledColours['red']!;
    return net.addElement(
      Diode(id, anode, cathode, forwardVolts: vf, seriesOhms: rs),
    );
  }

  /// A board pin driving [n]: its volts behind its output resistance.
  Driver pin(Net n, BoardSpec board, {required bool high}) {
    final d = net.addDriver(
      n,
      'board.pin',
      ratedMilliamps: board.family.ratedMilliamps,
      maxMilliamps: board.family.maxMilliamps,
    );
    _pins.add((d, high ? board.family.volts : 0, board.family.outputOhms));
    return d;
  }

  final _pins = <(Driver, double, double)>[];

  void solve() {
    net.build();
    net.batch(() {
      for (final (d, v, r) in _pins) {
        d.set(v, r);
      }
    });
  }
}

/// The model of scene [kind] with [a], drawn for [board].
Map<String, Object?> buildLessonSceneModel(
  String kind,
  LessonSceneArgs a,
  BoardSpec board, {
  String? circuit,
  Map<String, Object?>? trace,
}) => switch (kind) {
  'loop' => _loop(a),
  'ohms-law' => _ohmsLaw(a),
  'divider' => _divider(a),
  'pull' => _pull(a, board),
  'led-resistor' => _ledResistor(a, board),
  'pwm-brightness' => _pwmBrightness(a, board),
  'adc' => _adc(a, board),
  'transistor' => _transistor(a, board),
  'relay' => _relay(a),
  'capacitor' => _capacitor(a),
  'breadboard' => _breadboard(a),
  'level-shift' => _levelShift(a, board),
  'pwm' => _pwm(a, board),
  'serial' => _serial(a),
  'i2c' => _i2c(a),
  'onewire' => _onewire(a),
  'ultrasonic' => _ultrasonic(a),
  'bounce' => _bounce(a),
  'timing' => _timing(a, board, circuit, trace),
  'wifi-join' => _wifiJoin(a, circuit),
  'web-request' => _webRequest(a),
  'mqtt' => _mqtt(a),
  'ble' => _ble(a),
  'deep-sleep' => _deepSleep(a),
  'cores' => _cores(a),
  'pinout' => _pinout(a, board, circuit),
  _ =>
    _moreSceneModel(kind, a, board, circuit: circuit, trace: trace) ??
        (throw ArgumentError('There is no scene "$kind".')),
};

// ------------------------------------------------------------ the circuits

Map<String, Object?> _loop(LessonSceneArgs a) {
  final v = a.number('volts', 5);
  final ohms = a.number('ohms', 470);
  final colour = a.text('color', 'red');
  final closed = a.flag('closed');
  final dc = _Dc();
  final top = dc.supply('V+', v);
  final s = dc.node('after switch');
  final mid = dc.node('LED +');
  final sw = dc.contact('switch', top, s);
  dc.resistor('resistor', s, mid, ohms);
  final led = dc.led('led', mid, dc.gnd, colour);
  sw.closed = closed;
  dc.solve();
  final i = led.current;
  final ma = i * 1000;
  return {
    'nodes': {'top': v, 'switch': s.voltage, 'led': mid.voltage},
    'amps': i,
    'flow': flowOf(i),
    'closed': closed,
    'color': colour,
    'led': (ma / 20).clamp(0.0, 1.0),
    'readouts': [
      _readout('Current', milliamps(ma)),
      _readout('Across the resistor', voltsText(s.voltage - mid.voltage)),
      _readout('Across the LED', voltsText(mid.voltage)),
    ],
    'describe': closed
        ? 'A ${voltsText(v)} supply pushes ${milliamps(ma)} round the loop: '
              'through the closed switch, the ${ohmsText(ohms)} resistor and '
              'the $colour LED, and back to the supply.'
        : 'The switch is open, so the loop is broken and no current flows. '
              'The LED is dark.',
  };
}

Map<String, Object?> _ohmsLaw(LessonSceneArgs a) {
  final v = a.number('volts', 5);
  final ohms = a.number('ohms', 1000);
  final dc = _Dc();
  final top = dc.supply('V+', v);
  final r = dc.resistor('r', top, dc.gnd, ohms);
  dc.solve();
  final ma = r.current * 1000;
  return {
    'nodes': {'top': v},
    'amps': r.current,
    'flow': flowOf(r.current),
    'readouts': [
      _readout('V', voltsText(v)),
      _readout('R', ohmsText(ohms)),
      _readout('I = V / R', milliamps(ma)),
    ],
    'sum': 'I = ${voltsText(v)} / ${ohmsText(ohms)} = ${milliamps(ma)}',
    'describe':
        '${voltsText(v)} across ${ohmsText(ohms)} drives ${milliamps(ma)}, '
        'because I = V / R.',
  };
}

Map<String, Object?> _divider(LessonSceneArgs a) {
  final v = a.number('volts', 5);
  final r1 = a.number('r1', 10000);
  final r2 = a.number('r2', 10000);
  final dc = _Dc();
  final top = dc.supply('V+', v);
  final mid = dc.node('out');
  final top1 = dc.resistor('r1', top, mid, r1);
  dc.resistor('r2', mid, dc.gnd, r2);
  dc.solve();
  final out = mid.voltage;
  return {
    'nodes': {'top': v, 'out': out},
    'amps': top1.current,
    'flow': flowOf(top1.current),
    'readouts': [
      _readout('Out', voltsText(out)),
      _readout('Current', milliamps(top1.current * 1000)),
      _readout('Out / supply', '${(out / (v == 0 ? 1 : v) * 100).round()} %'),
    ],
    'sum':
        'Out = ${voltsText(v)} x ${ohmsText(r2)} / '
        '(${ohmsText(r1)} + ${ohmsText(r2)}) = ${voltsText(out)}',
    'describe':
        'R1 ${ohmsText(r1)} on top and R2 ${ohmsText(r2)} below share the '
        '${voltsText(v)} supply. The point between them sits at '
        '${voltsText(out)}.',
  };
}

String _levelWord(Net n) =>
    n.floating ? 'floating' : ((n.level ?? false) ? 'HIGH' : 'LOW');

Map<String, Object?> _pull(LessonSceneArgs a, BoardSpec board) {
  final mode = a.text('mode', 'up');
  final ohms = a.number('ohms', 10000);
  final pressed = a.flag('pressed');
  final v = board.family.volts;
  final dc = _Dc();
  final top = dc.supply('V+', v);
  final pin = dc.node('pin');
  pin
    ..lowBelow = board.family.lowBelow
    ..highAbove = board.family.highAbove;
  Resistor? r;
  final Switch button;
  switch (mode) {
    case 'up':
      r = dc.resistor('pull', top, pin, ohms);
      button = dc.contact('button', pin, dc.gnd);
    case 'down':
      button = dc.contact('button', top, pin);
      r = dc.resistor('pull', pin, dc.gnd, ohms);
    default:
      button = dc.contact('button', pin, dc.gnd);
  }
  button.closed = pressed;
  dc.solve();
  final level = _levelWord(pin);
  final i = r?.current.abs() ?? button.current.abs();
  final pinV = pin.floating ? null : pin.voltage;
  return {
    'mode': mode,
    'pressed': pressed,
    'level': level,
    'nodes': {'top': v, 'pin': ?pinV},
    'amps': i,
    'flow': flowOf(i),
    'readouts': [
      _readout('digitalRead', level, tone: level == 'floating' ? 'warn' : null),
      _readout('Pin', pinV == null ? 'no fixed voltage' : voltsText(pinV)),
      _readout('Current', milliamps(i * 1000)),
    ],
    'describe': switch ((mode, pressed)) {
      ('up', false) =>
        'The pull-up holds the pin at ${voltsText(v)}, so it reads HIGH. '
            'Nothing flows while the button is up.',
      ('up', true) =>
        'The held button joins the pin to ground, so it reads LOW. '
            '${milliamps(i * 1000)} flows through the pull-up.',
      ('down', false) => 'The pull-down holds the pin at 0 V, so it reads LOW.',
      ('down', true) =>
        'The held button joins the pin to the supply, so it reads HIGH. '
            '${milliamps(i * 1000)} flows through the pull-down.',
      (_, false) =>
        'With no resistor and the button up, nothing holds the pin, so it '
            'floats and reads whatever noise is near.',
      _ => 'The held button joins the pin to ground, so it reads LOW.',
    },
  };
}

Map<String, Object?> _ledResistor(LessonSceneArgs a, BoardSpec board) {
  final ohms = a.number('ohms', 220);
  final colour = a.text('color', 'red');
  final dc = _Dc();
  final out = dc.node('pin');
  final mid = dc.node('LED +');
  final drv = dc.pin(out, board, high: true);
  dc.resistor('resistor', out, mid, math.max(ohms, 0.01));
  final led = dc.led('led', mid, dc.gnd, colour);
  dc.solve();
  final ma = led.current * 1000;
  final rated = board.family.ratedMilliamps;
  final tone = ma > board.family.maxMilliamps
      ? 'bad'
      : ma > rated
      ? 'warn'
      : null;
  return {
    'nodes': {'pin': out.voltage, 'led': mid.voltage},
    'amps': led.current,
    'flow': flowOf(led.current),
    'color': colour,
    'led': (ma / 20).clamp(0.0, 1.0),
    'over': tone != null,
    'readouts': [
      _readout('Current', milliamps(ma), tone: tone),
      _readout('LED takes', voltsText(mid.voltage)),
      _readout('Resistor takes', voltsText(out.voltage - mid.voltage)),
      _readout('Pin', '${voltsText(out.voltage)}, rated ${rated.round()} mA'),
    ],
    'sum':
        'I = (${voltsText(board.family.volts)} - ${voltsText(mid.voltage)}) / '
        '(${ohmsText(ohms)} + the pin\'s ${_trim(board.family.outputOhms, 0)} Ohm) '
        '= ${milliamps(ma)}',
    'pinCurrent': drv.current,
    'describe': tone == null
        ? '${_article(board.name)} ${board.name} pin at ${voltsText(board.family.volts)} lights '
              'the $colour LED through ${ohmsText(ohms)}: the LED takes '
              '${voltsText(mid.voltage)}, the resistor the rest, and '
              '${milliamps(ma)} flows, inside the pin\'s ${rated.round()} mA.'
        : 'With only ${ohmsText(ohms)}, ${milliamps(ma)} would flow, more '
              'than the pin\'s ${rated.round()} mA. The LED burns out and the '
              'pin can be damaged. Use a bigger resistor.',
  };
}

/// A pin's waveform over [periods] periods at [hz] and [duty] 0 to 1, in
/// microseconds.
List<List<num>> _square(double hz, double duty, {int periods = 3}) {
  final p = 1e6 / hz;
  final high = p * duty.clamp(0.0, 1.0);
  final out = <List<num>>[];
  for (var i = 0; i < periods; i++) {
    final t = i * p;
    if (high > 0) out.add([t, 1]);
    if (high < p) out.add([t + high, 0]);
  }
  if (out.isEmpty || out.first[0] != 0) out.insert(0, [0, duty >= 1 ? 1 : 0]);
  return out;
}

Map<String, Object?> _pwmBrightness(LessonSceneArgs a, BoardSpec board) {
  final duty = a.number('duty', 50) / 100;
  final hz = a.number('hz', 490);
  final on = _ledResistor(
    LessonSceneArgs({
      'ohms': a.text('ohms', '220'),
      'color': a.text('color', 'red'),
    }),
    board,
  );
  final onAmps = on['amps']! as double;
  final avg = onAmps * duty;
  return {
    'lanes': [
      {'name': 'Pin', 'levels': _square(hz, duty)},
    ],
    'span': 3e6 / hz,
    'unit': 'us',
    'duty': duty,
    'led': (avg * 1000 / 20).clamp(0.0, 1.0),
    'amps': avg,
    'flow': flowOf(avg),
    'readouts': [
      _readout('Duty', '${(duty * 100).round()} %'),
      _readout('On for', timeText(duty / hz)),
      _readout('Average current', milliamps(avg * 1000)),
    ],
    'describe':
        'The pin is on ${(duty * 100).round()} % of each '
        '${timeText(1 / hz)} period, far too fast to see, so the LED looks '
        'steady at about ${(duty * 100).round()} % brightness: '
        '${milliamps(avg * 1000)} on average.',
  };
}

int _attenuation(String name) => switch (name) {
  '0db' => 0,
  '2.5db' => 1,
  '6db' => 2,
  _ => 3,
};

Map<String, Object?> _adc(LessonSceneArgs a, BoardSpec board) {
  final volts = a.number('volts', 2.5);
  final atten = board.adc.ranges.isEmpty ? 0 : _attenuation(a.text('atten'));
  final bits = board.adc.bits;
  final top = (1 << bits) - 1;
  final (lo, hi) = board.adc.range(atten);
  final reading = board.adc.read(volts, atten, bits);
  final step = (hi - lo) / (top + 1);
  final clipped = volts > hi || volts < lo;
  return {
    // A converter with one range has no attenuation to pick.
    if (board.adc.ranges.isEmpty) 'hideControls': ['atten'],
    'volts': volts,
    'range': [lo, hi],
    'reading': reading,
    'top': top,
    'fraction': top == 0 ? 0 : reading / top,
    'readouts': [
      _readout('analogRead', '$reading of $top', tone: clipped ? 'warn' : null),
      _readout('Range', '${voltsText(lo)} to ${voltsText(hi)}'),
      _readout('One step', '${(step * 1000).toStringAsFixed(2)} mV'),
    ],
    'sum': lo == 0
        ? 'reading = ${voltsText(volts)} / ${voltsText(hi)} x ${top + 1} '
              '= $reading'
        : 'reading = (${voltsText(volts)} - ${voltsText(lo)}) / '
              '(${voltsText(hi)} - ${voltsText(lo)}) x ${top + 1} = $reading',
    'describe':
        '${voltsText(volts)} on the ${board.name}\'s $bits-bit converter, '
        'which reads ${voltsText(lo)} to ${voltsText(hi)}'
        '${board.adc.ranges.isEmpty ? '' : ' at this attenuation'}, gives '
        '$reading out of $top.'
        '${clipped ? ' The voltage is outside the range, so the reading is stuck at the end.' : ''}',
  };
}

Map<String, Object?> _transistor(LessonSceneArgs a, BoardSpec board) {
  final v = a.number('volts', 5);
  final baseOhms = a.number('base', 1000);
  final load = a.number('load', 100);
  final on = a.flag('on');
  final dc = _Dc();
  final top = dc.supply('V+', v);
  final pin = dc.node('pin');
  final base = dc.node('base');
  final col = dc.node('collector');
  dc.pin(pin, board, high: on);
  dc.resistor('rb', pin, base, baseOhms);
  dc.resistor('load', top, col, load);
  final q = dc.net.addElement(Bjt('q1', col, base, dc.gnd));
  dc.solve();
  final ic = q.current;
  final ib = q.baseCurrent;
  final mode = switch (q.mode) {
    BjtMode.cutoff => 'off',
    BjtMode.active => 'part on',
    BjtMode.saturated => 'fully on',
  };
  return {
    'on': on,
    'mode': mode,
    'nodes': {'top': v, 'pin': pin.voltage, 'collector': col.voltage},
    'amps': ic,
    'base': ib,
    'flow': flowOf(ic),
    'baseFlow': flowOf(ib),
    'readouts': [
      _readout('Pin gives', milliamps(ib * 1000)),
      _readout('Load gets', milliamps(ic * 1000)),
      _readout('Transistor', mode),
    ],
    'describe': on
        ? 'The pin sends ${milliamps(ib * 1000)} into the base through '
              '${ohmsText(baseOhms)}, and the transistor lets '
              '${milliamps(ic * 1000)} through the load from the '
              '${voltsText(v)} supply. The pin never carries the load.'
        : 'The pin is low, so no base current flows and the transistor is '
              'off. The load gets nothing.',
  };
}

Map<String, Object?> _relay(LessonSceneArgs a) {
  final v = a.number('volts', 5);
  final coil = a.number('coil', 70);
  final on = a.flag('on');
  final diode = a.flag('diode');
  final dc = _Dc();
  final top = dc.supply('V+', v);
  final low = dc.node('coil -');
  final r = dc.resistor('coil', top, low, coil);
  final sw = dc.contact('transistor', low, dc.gnd);
  if (diode) {
    dc.net.addElement(
      Diode('flyback', low, top, forwardVolts: 0.7, seriesOhms: 0.5),
    );
  }
  sw.closed = on;
  dc.solve();
  final ma = r.current * 1000;
  final pulls = r.current >= 0.5 * v / coil && on;
  final kick = diode
      ? 'is held to ${voltsText(v + 0.7)} by the diode'
      : 'jumps far above ${voltsText(v)}, enough to kill the transistor';
  return {
    'on': on,
    'diode': diode,
    'closed': pulls,
    'nodes': {'top': v},
    'amps': r.current,
    'flow': flowOf(r.current),
    'readouts': [
      _readout('Coil current', milliamps(ma)),
      _readout('Contact', pulls ? 'closed' : 'open'),
      _readout(
        'When it lets go',
        diode ? 'clamped by the diode' : 'a high voltage kick',
        tone: diode ? null : 'bad',
      ),
    ],
    'kick': kick,
    'describe': on
        ? '${milliamps(ma)} through the ${ohmsText(coil)} coil makes a magnet '
              'that pulls the contact closed. When the coil is switched off its '
              'voltage $kick.'
        : 'The coil is off and the spring holds the contact open. As it '
              'turns off, the coil\'s voltage $kick.',
  };
}

Map<String, Object?> _capacitor(LessonSceneArgs a) {
  final v = a.number('volts', 5);
  final ohms = a.number('ohms', 10000);
  final farads = a.number('farads', 100e-6);
  final tau = ohms * farads;
  final curve = [
    for (var i = 0; i <= 50; i++)
      [i * tau * 5 / 50, v * (1 - math.exp(-i * 5 / 50))],
  ];
  return {
    'tau': tau,
    'span': tau * 5,
    'unit': 's',
    'curve': curve,
    'volts': v,
    'readouts': [
      _readout('R x C', timeText(tau)),
      _readout('After R x C', '${voltsText(v * 0.632)} (63 %)'),
      _readout('Nearly full', 'after ${timeText(5 * tau)}'),
    ],
    'describe':
        'Through ${ohmsText(ohms)}, a ${formatSi(farads, 'F')} capacitor '
        'charges to 63 % of ${voltsText(v)} in ${timeText(tau)}, one time '
        'constant, and is nearly full after ${timeText(5 * tau)}.',
  };
}

Map<String, Object?> _breadboard(LessonSceneArgs a) {
  final size = a.text('size', 'half');
  final bb = Breadboard(size, rails: a.text('rails', 'split'));
  final hole = a.text('hole', 'a5');
  final known = bb.has(hole);
  final strip = known ? bb.stripOf(hole) : null;
  final lit = strip == null ? const <String>[] : bb.holesOf(strip);
  final rail = Breadboard.parseHole(hole)?.$1;
  final isRail = rail != null && Breadboard.isRail(rail);
  return {
    'size': size,
    'columns': bb.columns,
    'split': bb.split,
    'splitAfter': bb.split ? fullRailSplit : null,
    'hole': hole,
    'lit': lit,
    'readouts': [
      _readout('Hole', hole),
      _readout('Joined to', '${lit.length - 1} other holes'),
      _readout('Rails', bb.split ? 'split in the middle' : 'end to end'),
    ],
    'problem': known
        ? null
        : 'The ${bb.columns}-column board has no hole $hole.',
    'describe': !known
        ? 'There is no hole $hole on this board.'
        : isRail
        ? 'Hole $hole is on a rail. The rail joins ${lit.length} holes down '
              'the board${bb.split ? ', and stops at the gap in the middle' : ''}.'
        : 'Hole $hole is one of the five holes ${lit.join(', ')}, joined '
              'under the board. Nothing joins across the centre channel.',
  };
}

Map<String, Object?> _levelShift(LessonSceneArgs a, BoardSpec board) {
  final mode = a.text('mode', 'divider');
  final r1 = a.number('r1', 1000);
  final r2 = a.number('r2', 2000);
  final dc = _Dc();
  final src = dc.supply('5 V signal', 5);
  final pin = dc.node('3.3 V pin');
  switch (mode) {
    case 'direct':
      dc.resistor('wire', src, pin, 0.05);
    case 'divider':
      dc.resistor('r1', src, pin, r1);
      dc.resistor('r2', pin, dc.gnd, r2);
    default:
      // A shifter's low side is pulled up to the 3.3 V supply.
      dc.resistor('pull', dc.supply('3.3 V', 3.3), pin, 10000);
  }
  dc.solve();
  final limit = esp32Pins.inputLimit;
  final ok = pin.voltage <= limit;
  final reads = pin.voltage >= esp32Pins.highAbove;
  return {
    'mode': mode,
    'nodes': {'top': 5, 'pin': pin.voltage},
    'ok': ok,
    'readouts': [
      _readout(
        'At the 3.3 V pin',
        voltsText(pin.voltage),
        tone: ok ? null : 'bad',
      ),
      _readout('Most it takes', voltsText(limit)),
      _readout('Reads', reads ? 'HIGH' : 'LOW'),
    ],
    'describe': switch (mode) {
      'direct' =>
        'Straight in, the 3.3 V pin gets the full 5 V, above the '
            '${voltsText(limit)} it can take. That can damage the pin at once.',
      'divider' =>
        'R1 ${ohmsText(r1)} and R2 ${ohmsText(r2)} bring the 5 V signal '
            'down to ${voltsText(pin.voltage)}: high enough to read HIGH and '
            '${ok ? 'safe' : 'still too high'} for the pin.',
      _ =>
        'A level shifter gives the 3.3 V side its own 3.3 V high, so the pin '
            'sees ${voltsText(pin.voltage)} and the 5 V side sees 5 V.',
    },
  };
}

// ------------------------------------------------------------ the timings

Map<String, Object?> _pwm(LessonSceneArgs a, BoardSpec board) {
  final duty = a.number('duty', 25) / 100;
  final hz = a.number('hz', 490);
  final p = 1e6 / hz;
  final v = board.family.volts;
  return {
    'lanes': [
      {'name': 'Pin', 'levels': _square(hz, duty)},
    ],
    'span': 3 * p,
    'unit': 'us',
    'marks': [
      {'lane': 0, 'from': 0, 'to': p, 'label': 'period ${timeText(1 / hz)}'},
      if (duty > 0)
        {
          'lane': 0,
          'from': p,
          'to': p + p * duty,
          'label': 'high ${timeText(duty / hz)}',
        },
    ],
    'duty': duty,
    'readouts': [
      _readout('Frequency', '${_trim(hz, 1)} Hz'),
      _readout('Duty', '${(duty * 100).round()} %'),
      _readout('Average', voltsText(v * duty)),
    ],
    'describe':
        'A ${_trim(hz, 1)} Hz PWM signal repeats every ${timeText(1 / hz)} '
        'and is high ${(duty * 100).round()} % of each period, '
        '${timeText(duty / hz)}, so it averages ${voltsText(v * duty)}.',
  };
}

int? _byte(String text) {
  final t = text.trim();
  if (t.length == 1) return t.codeUnitAt(0);
  if (t.startsWith('0x') || t.startsWith('0X')) {
    return int.tryParse(t.substring(2), radix: 16);
  }
  if (t.startsWith('0b')) return int.tryParse(t.substring(2), radix: 2);
  return int.tryParse(t);
}

String _hex(int b) => '0x${b.toRadixString(16).toUpperCase().padLeft(2, '0')}';
String _bin(int b, [int width = 8]) => b.toRadixString(2).padLeft(width, '0');

Map<String, Object?> _serial(LessonSceneArgs a) {
  final b = _byte(a.text('byte', 'A'));
  if (b == null || b > 255) {
    return {
      'problem': 'byte is one letter, or a number such as 65 or 0x41.',
      'describe': '',
    };
  }
  final baud = a.number('baud', 9600);
  final bit = 1e6 / baud;
  final levels = <List<num>>[
    [0, 1],
    [bit, 0],
  ];
  final marks = <Map<String, Object?>>[
    {'lane': 0, 'from': bit, 'to': 2 * bit, 'label': 'start'},
  ];
  for (var i = 0; i < 8; i++) {
    final v = (b >> i) & 1;
    final t = (2 + i) * bit;
    levels.add([t, v]);
    marks.add({'lane': 0, 'from': t, 'to': t + bit, 'label': '$v'});
  }
  levels.add([10 * bit, 1]);
  marks.add({'lane': 0, 'from': 10 * bit, 'to': 11 * bit, 'label': 'stop'});
  final shown = b >= 32 && b < 127 ? '"${String.fromCharCode(b)}"' : _hex(b);
  return {
    'lanes': [
      {'name': 'TX', 'levels': _merge(levels)},
    ],
    'span': 12 * bit,
    'unit': 'us',
    'marks': marks,
    'readouts': [
      _readout('Byte', '$shown = ${_hex(b)} = ${_bin(b)}'),
      _readout('One bit', timeText(bit / 1e6)),
      _readout('Whole frame', timeText(10 * bit / 1e6)),
    ],
    'describe':
        'At ${_trim(baud, 0)} baud each bit lasts ${timeText(bit / 1e6)}. '
        'The line rests high, drops for the start bit, sends $shown '
        '(${_bin(b)}) lowest bit first, then goes high for the stop bit.',
  };
}

/// [levels] with repeats of the same level taken out.
List<List<num>> _merge(List<List<num>> levels) {
  final out = <List<num>>[];
  for (final l in levels) {
    if (out.isNotEmpty && out.last[1] == l[1]) continue;
    if (out.isNotEmpty && out.last[0] == l[0]) out.removeLast();
    out.add(l);
  }
  return out;
}

Map<String, Object?> _i2c(LessonSceneArgs a) {
  final address = _byte(a.text('address', '0x27'));
  if (address == null || address > 0x7f) {
    return {
      'problem': 'address is a 7-bit address such as 0x27 or 0x3C.',
      'describe': '',
    };
  }
  final read = a.text('rw', 'write') == 'read';
  final ack = a.flag('ack');
  final data = a.raw['data'] == null ? null : _byte(a.text('data'));
  if (a.raw['data'] != null && (data == null || data > 255)) {
    return {'problem': 'data is a byte such as 0x41.', 'describe': ''};
  }
  // Microseconds at 100 kHz: a bit is 10 us, SCL high for its second half.
  const bit = 10.0;
  final sda = <List<num>>[
    [0, 1],
    [3, 0],
  ];
  final scl = <List<num>>[
    [0, 1],
    [8, 0],
  ];
  final marks = <Map<String, Object?>>[
    {'lane': 0, 'from': 0, 'to': 8, 'label': 'start'},
  ];
  var t = 10.0;
  void clockBit(int v, String label) {
    sda.add([t, v]);
    scl
      ..add([t + bit / 2, 1])
      ..add([t + bit, 0]);
    marks.add({'lane': 0, 'from': t, 'to': t + bit, 'label': label});
    t += bit;
  }

  final bits = [for (var i = 6; i >= 0; i--) (address >> i) & 1];
  for (final v in bits) {
    clockBit(v, '$v');
  }
  clockBit(read ? 1 : 0, read ? 'R' : 'W');
  clockBit(ack ? 0 : 1, ack ? 'ACK' : 'NACK');
  if (data != null && ack) {
    for (var i = 7; i >= 0; i--) {
      clockBit((data >> i) & 1, '${(data >> i) & 1}');
    }
    clockBit(0, 'ACK');
  }
  // Stop: SDA rises while SCL is high.
  sda.add([t, 0]);
  scl.add([t + 2, 1]);
  sda.add([t + 5, 1]);
  marks.add({'lane': 0, 'from': t, 'to': t + 8, 'label': 'stop'});
  return {
    'lanes': [
      {'name': 'SDA', 'levels': _merge(sda)},
      {'name': 'SCL', 'levels': _merge(scl)},
    ],
    'span': t + 10,
    'unit': 'us',
    'marks': marks,
    'readouts': [
      _readout('Address', '${_hex(address)} = ${_bin(address, 7)}'),
      _readout('Then', read ? 'read (1)' : 'write (0)'),
      _readout(
        'Answer',
        ack ? 'ACK: a part has this address' : 'NACK: nothing answered',
        tone: ack ? null : 'warn',
      ),
    ],
    'describe':
        'The board pulls SDA low while SCL is high to start, clocks out the '
        'address ${_hex(address)} as ${_bin(address, 7)} highest bit first, '
        'then ${read ? '1 to read' : '0 to write'}. '
        '${ack ? 'The part at that address pulls SDA low on the ninth clock: ACK.' : 'Nothing pulls SDA low on the ninth clock: NACK, no part at that address.'}'
        '${data != null && ack ? ' Then the data byte ${_hex(data)} follows with its own ACK.' : ''}'
        ' SDA rising while SCL is high stops it.',
  };
}

Map<String, Object?> _onewire(LessonSceneArgs a) {
  final b = _byte(a.text('byte', '0xCC'));
  if (b == null || b > 255) {
    return {'problem': 'byte is a byte such as 0xCC or 0x44.', 'describe': ''};
  }
  final presence = a.flag('presence');
  // As the simulator's sensor answers: 480 us reset, presence 120 us after
  // it for 120 us, then 60 us slots with a 6 us low for a 1 and 60 for a 0.
  final levels = <List<num>>[
    [0, 1],
    [20, 0],
    [500, 1],
  ];
  final marks = <Map<String, Object?>>[
    {'lane': 0, 'from': 20, 'to': 500, 'label': 'reset 480 us'},
  ];
  if (presence) {
    levels
      ..add([530, 0])
      ..add([650, 1]);
    marks.add({'lane': 0, 'from': 530, 'to': 650, 'label': 'presence'});
  }
  var t = 980.0;
  for (var i = 0; i < 8; i++) {
    final v = (b >> i) & 1;
    levels
      ..add([t, 0])
      ..add([t + (v == 1 ? 6 : 60), 1]);
    marks.add({'lane': 0, 'from': t, 'to': t + 70, 'label': '$v'});
    t += 70;
  }
  return {
    'lanes': [
      {'name': 'DQ', 'levels': _merge(levels)},
    ],
    'span': t + 40,
    'unit': 'us',
    'marks': marks,
    'readouts': [
      _readout('Reset', '480 us low'),
      _readout(
        'Presence',
        presence ? 'the sensor pulls low' : 'no answer',
        tone: presence ? null : 'warn',
      ),
      _readout('Byte', '${_hex(b)} = ${_bin(b)}, lowest bit first'),
    ],
    'describe':
        'The board holds the wire low for 480 us to reset it. '
        '${presence ? 'The sensor answers by pulling it low for a moment: it is there.' : 'Nothing pulls it low after: no sensor answered.'} '
        'Then each bit of ${_hex(b)} is a 60 us slot, lowest bit first: a '
        'short low for a 1 and a long low for a 0.',
  };
}

Map<String, Object?> _ultrasonic(LessonSceneArgs a) {
  final cm = a.number('cm', 20);
  final celsius = a.number('celsius', 20);
  // The same as the simulator's sensor: there and back at the speed of
  // sound in air at that temperature.
  final speed = 331.3 + 0.606 * celsius;
  final echoUs = 2 * cm / 100 / speed * 1e6;
  const burst = 200.0;
  final start = 10 + burst + 250;
  return {
    'lanes': [
      {
        'name': 'TRIG',
        'levels': [
          [0, 0],
          [0, 1],
          [10, 0],
        ],
      },
      {
        'name': 'ECHO',
        'levels': [
          [0, 0],
          [start, 1],
          [start + echoUs, 0],
        ],
      },
    ],
    'span': start + echoUs + 300,
    'unit': 'us',
    'marks': [
      {'lane': 0, 'from': 0, 'to': 10, 'label': '10 us'},
      {'lane': 0, 'from': 10, 'to': 10 + burst, 'label': '8 bursts'},
      {
        'lane': 1,
        'from': start,
        'to': start + echoUs,
        'label': timeText(echoUs / 1e6),
      },
    ],
    'readouts': [
      _readout('Echo high for', timeText(echoUs / 1e6)),
      _readout('Sound', '${speed.toStringAsFixed(1)} m/s'),
      _readout('Distance', '${_trim(echoUs / (2e4 / speed), 1)} cm'),
    ],
    'describe':
        'A 10 us pulse on TRIG sends eight bursts of sound. ECHO then stays '
        'high for ${timeText(echoUs / 1e6)}, the time the sound took to the '
        'object and back. At ${speed.toStringAsFixed(1)} m/s that is '
        '${_trim(cm, 1)} cm.',
  };
}

/// [raw] (time and level pairs, from the start) as a debounce that waits
/// [waitUs] of steady input before it changes.
List<List<num>> debounced(List<List<num>> raw, double waitUs, double endUs) {
  if (raw.isEmpty) return const [];
  final out = <List<num>>[
    [0, raw.first[1]],
  ];
  for (var i = 0; i < raw.length; i++) {
    final until = i + 1 < raw.length ? raw[i + 1][0] : endUs;
    final settled = raw[i][0] + waitUs;
    if (settled <= until && raw[i][1] != out.last[1]) {
      out.add([settled, raw[i][1]]);
    }
  }
  return out;
}

/// The button's contact on a pulled-up pin, pressed and let go, from the
/// simulator's own button and its pin history.
List<List<num>> buttonBounce(double bounceMs, {double holdMs = 40}) {
  final text =
      'format: 1\n'
      'board: uno\n'
      'parts:\n'
      '  - {id: btn, kind: button, props: {bounce_ms: $bounceMs}}\n'
      '  - {id: r1, kind: resistor, props: {ohms: 10000}}\n'
      'nets:\n'
      '  - [board.D2, btn.a, r1.b]\n'
      '  - [btn.b, board.GND]\n'
      '  - [r1.a, board.5V]\n';
  final sim = Simulation(loadCircuit(text).orThrow);
  final gpio = sim.board.resolve('D2')!.gpio!;
  const leadNs = 5 * nsPerMs;
  sim.runUntilNs(leadNs);
  sim.control('btn', 'pressed', true);
  sim.runUntilNs(leadNs + (holdMs * nsPerMs).round());
  sim.control('btn', 'pressed', false);
  sim.runUntilNs(leadNs + ((holdMs + 45) * nsPerMs).round());
  final out = <List<num>>[
    [0, 1],
  ];
  for (final c in sim.history(gpio)) {
    final level = c.level == null ? -1 : (c.level! ? 1 : 0);
    out.add([c.time / nsPerUs, level]);
  }
  unawaitedDispose(sim);
  return _merge(out);
}

void unawaitedDispose(Simulation sim) {
  // Nothing ran on a timer, so the disposal has nothing to wait for.
  sim.dispose().ignore();
}

Map<String, Object?> _bounce(LessonSceneArgs a) {
  final bounceMs = a.number('bounce_ms', 10);
  final waitMs = a.number('debounce_ms', 20);
  const holdMs = 40.0;
  final raw = buttonBounce(bounceMs, holdMs: holdMs);
  final end = (5 + holdMs + 45) * 1000.0;
  final clean = debounced(raw, waitMs * 1000, end);
  final flips = raw.length - 1;
  final cleanFlips = clean.length - 1;
  return {
    'lanes': [
      {'name': 'Contact', 'levels': raw},
      {'name': 'Debounced', 'levels': clean},
    ],
    'span': end,
    'unit': 'us',
    'marks': [
      {
        'lane': 0,
        'from': 5000,
        'to': 5000 + bounceMs * 1000,
        'label': 'bounce',
      },
      {
        'lane': 1,
        'from': 5000,
        'to': 5000 + waitMs * 1000,
        'label': 'wait ${_trim(waitMs, 1)} ms',
      },
    ],
    'readouts': [
      _readout('Contact changes', '$flips'),
      _readout(
        'Debounced changes',
        '$cleanFlips',
        tone: cleanFlips == 2 ? null : 'warn',
      ),
      if (clean.length > 1)
        _readout('Press counted after', timeText((clean[1][0] - 5000) / 1e6)),
    ],
    'describe':
        'One press and release made the contact change $flips times as it '
        'bounced for ${_trim(bounceMs, 1)} ms each way. Waiting '
        '${_trim(waitMs, 1)} ms for it to settle leaves $cleanFlips changes'
        '${cleanFlips == 2 ? ': one press and one release.' : '. The wait is shorter than the bounce, so a press can count twice.'}',
  };
}

Map<String, Object?> _timing(
  LessonSceneArgs a,
  BoardSpec board,
  String? circuit,
  Map<String, Object?>? trace,
) {
  final pins = a.pins('pins');
  final fromMs = a.number('from_ms', 0);
  final toMs = a.number('to_ms', 2000);
  if (pins.isEmpty) {
    return {
      'problem': 'pins names the pins to draw, such as D9.',
      'describe': '',
    };
  }
  if (toMs <= fromMs) {
    return {'problem': 'to_ms is after from_ms.', 'describe': ''};
  }
  if (circuit != null) {
    final c = loadCircuit(circuit).circuit;
    if (c != null) {
      final b = boardById(c.board) ?? board;
      final wired = {
        for (final n in c.nets)
          for (final p in n.pins)
            if (p.isBoard) ?b.resolve(p.pin)?.gpio,
      };
      for (final p in pins) {
        final g = b.resolve(p)?.gpio;
        final onBoard = g != null && b.usesOf(g).contains(PinUse.led);
        if (g == null || (!wired.contains(g) && !onBoard)) {
          return {
            'problem': 'The lesson\'s circuit does not wire $p.',
            'describe': '',
          };
        }
      }
    }
  }
  final got = <String, Map<String, Object?>>{
    for (final p in (trace?['pins'] as List? ?? const []))
      '${(p as Map)['pin']}': p.cast<String, Object?>(),
  };
  final lanes = <Map<String, Object?>>[];
  final readouts = <Map<String, Object?>>[];
  final said = <String>[];
  for (final pin in pins) {
    final p = got[pin];
    if (p == null) continue;
    final levels = [
      for (final c in p['levels'] as List? ?? const [])
        [((c as List)[0] as num) - fromMs, c[1] as num],
    ];
    lanes.add({'name': pin, 'levels': levels});
    final edges = (p['rising'] as num?)?.toInt() ?? 0;
    final duty = (p['duty'] as num?)?.toDouble() ?? 0;
    readouts.add(
      _readout(
        pin,
        '$edges rising ${edges == 1 ? 'edge' : 'edges'}, high '
        '${(duty * 100).round()} % of the time',
      ),
    );
    said.add(
      '$pin rises ${edges == 1 ? 'once' : '$edges times'} and is high '
      '${(duty * 100).round()} % of the '
      'time',
    );
  }
  return {
    'pending': trace == null,
    'pins': pins,
    'from_ms': fromMs,
    'to_ms': toMs,
    'lanes': lanes,
    'span': toMs - fromMs,
    'unit': 'ms',
    'readouts': readouts,
    'describe': trace == null
        ? 'The lesson runs in the simulator to draw ${pins.join(' and ')}.'
        : 'From ${_trim(fromMs, 0)} to ${_trim(toMs, 0)} ms of the lesson\'s '
              'run, ${said.join(', and ')}.',
  };
}

// ------------------------------------------------------------- the systems

Map<String, Object?> _sequence(
  List<String> actors,
  List<(int, int, String)> messages,
  String describe, {
  List<Map<String, Object?>> readouts = const [],
}) => {
  'actors': actors,
  'messages': [
    for (final (from, to, label) in messages)
      {'from': from, 'to': to, 'label': label},
  ],
  'readouts': readouts,
  'describe': describe,
};

/// The address the simulated router gives the first board, as
/// `NetworkWorld` hands it out.
const _firstAddress = '192.168.1.100';

Map<String, Object?> _wifiJoin(LessonSceneArgs a, String? circuit) {
  final ssid = a.text('ssid', 'Home');
  final name = a.text('name', 'den');
  final mdns = a.raw['mdns'] == null || a.flag('mdns');
  // The signal as the lesson's circuit gives it, else the simulator's
  // default for an access point.
  var rssi = -55;
  final wifi = circuit == null
      ? null
      : loadCircuit(circuit).circuit?.network?.wifi;
  for (final w in wifi ?? const <WifiSpec>[]) {
    if (w.ssid == ssid) rssi = w.rssi;
  }
  return _sequence(
    ['Board', 'Router'],
    [
      (0, 1, 'Who is out there? (scan)'),
      (1, 0, '"$ssid" here, signal $rssi dBm'),
      (0, 1, 'Join "$ssid" with the password'),
      (1, 0, 'Password right: joined'),
      (0, 1, 'An address, please (DHCP)'),
      (1, 0, 'Use $_firstAddress'),
      if (mdns) (0, 1, 'I am $name.local (mDNS)'),
    ],
    'The board scans and finds "$ssid" at $rssi dBm, joins it with the '
    'password, and asks the router for an address: it gets $_firstAddress.'
    '${mdns ? ' Then it tells the network its name, $name.local, so a phone can find it.' : ''}',
    readouts: [
      _readout('Network', '$ssid, $rssi dBm'),
      _readout('Address', _firstAddress),
      if (mdns) _readout('Name', '$name.local'),
    ],
  );
}

String _article(String word) =>
    'AEIOU'.contains(word.isEmpty ? 'x' : word[0].toUpperCase()) ? 'An' : 'A';

Map<String, Object?> _webRequest(LessonSceneArgs a) {
  final path = a.text('path', '/');
  final host = a.text('host', 'den.local');
  return _sequence(
    ['Browser', 'Board'],
    [
      (0, 1, 'GET $path, Host: $host'),
      (1, 0, '200 OK, text/html'),
      (1, 0, '<html> ... the page ... </html>'),
    ],
    'The browser asks $host for $path. The board\'s web server runs the '
    'handler for $path and answers 200 OK with the page.',
    readouts: [
      _readout('Asks for', 'http://$host$path'),
      _readout('Answer', '200 OK'),
    ],
  );
}

Map<String, Object?> _mqtt(LessonSceneArgs a) {
  final topic = a.text('topic', 'den/temp');
  final payload = a.text('payload', '21.5');
  return _sequence(
    ['Board', 'Broker', 'Phone', 'Hub'],
    [
      (2, 1, 'SUBSCRIBE $topic'),
      (3, 1, 'SUBSCRIBE ${topic.split('/').first}/#'),
      (0, 1, 'PUBLISH $topic "$payload"'),
      (1, 2, '$topic "$payload"'),
      (1, 3, '$topic "$payload"'),
    ],
    'The phone subscribes to $topic and the hub to everything under '
    '${topic.split('/').first}/. When the board publishes "$payload" on '
    '$topic, the broker hands it to both. The board never talks to them '
    'directly.',
    readouts: [
      _readout('Topic', topic),
      _readout('Message', payload),
      _readout('Delivered to', '2 subscribers'),
    ],
  );
}

Map<String, Object?> _ble(LessonSceneArgs a) {
  final name = a.text('name', 'Den lamp');
  final value = a.text('value', 'on');
  return _sequence(
    ['Board', 'Phone'],
    [
      (0, 1, 'Advertise "$name"'),
      (0, 1, 'Advertise "$name"'),
      (1, 0, 'Connect'),
      (1, 0, 'Write "$value" to the characteristic'),
      (0, 1, 'Notify: now $value'),
    ],
    'The board advertises "$name" a few times a second. A scanning phone '
    'sees it and connects, writes "$value" to the board\'s characteristic, '
    'and the board notifies the phone of its new state.',
    readouts: [
      _readout('Advertises as', name),
      _readout('Phone writes', value),
    ],
  );
}

Map<String, Object?> _deepSleep(LessonSceneArgs a) {
  final awakeS = a.number('awake_ms', 500) / 1000;
  final sleepS = a.number('sleep_s', 60);
  final awakeMa = a.number('awake_ma', 80);
  final sleepMa = a.number('sleep_ua', 10) / 1000;
  final battery = a.number('battery_mah', 2000);
  final cycle = awakeS + sleepS;
  final avg = (awakeMa * awakeS + sleepMa * sleepS) / cycle;
  final hours = battery / avg;
  final segments = [
    for (var i = 0; i < 2; i++) ...[
      {
        'from': i * cycle,
        'to': i * cycle + awakeS,
        'ma': awakeMa,
        'label': 'awake',
      },
      {
        'from': i * cycle + awakeS,
        'to': (i + 1) * cycle,
        'ma': sleepMa,
        'label': 'asleep',
      },
    ],
  ];
  return {
    'segments': segments,
    'span': 2 * cycle,
    'unit': 's',
    'peak': awakeMa,
    'average': avg,
    'readouts': [
      _readout('Average', milliamps(avg)),
      _readout('Battery lasts', timeText(hours * 3600)),
      _readout(
        'Awake',
        '${(awakeS / cycle * 100).toStringAsFixed(1)} % of the time',
      ),
    ],
    'sum':
        'average = (${_trim(awakeMa, 1)} mA x ${timeText(awakeS)} + '
        '${_trim(sleepMa * 1000, 1)} uA x ${timeText(sleepS)}) / '
        '${timeText(cycle)} = ${milliamps(avg)}',
    'describe':
        'Awake for ${timeText(awakeS)} at ${_trim(awakeMa, 1)} mA, then '
        'asleep for ${timeText(sleepS)} at ${_trim(sleepMa * 1000, 1)} uA, '
        'the board averages ${milliamps(avg)}, so a ${_trim(battery, 0)} mAh '
        'battery lasts about ${timeText(hours * 3600)}.',
  };
}

Map<String, Object?> _cores(LessonSceneArgs a) {
  final tasks = a.text('tasks', 'blink sensor').split(RegExp(r'\s+'));
  final first = tasks.isNotEmpty ? tasks.first : 'blink';
  final second = tasks.length > 1 ? tasks[1] : 'sensor';
  final one = a.number('cores', 2) < 2;
  final blocks = <Map<String, Object?>>[];
  for (var i = 0; i < 6; i++) {
    final t = i * 100.0;
    if (one) {
      // One core takes turns between everything.
      blocks
        ..add({'lane': 0, 'from': t, 'to': t + 20, 'label': 'Wi-Fi'})
        ..add({'lane': 0, 'from': t + 20, 'to': t + 40, 'label': first})
        ..add({'lane': 0, 'from': t + 40, 'to': t + 70, 'label': 'loop'})
        ..add({'lane': 0, 'from': t + 70, 'to': t + 85, 'label': second});
    } else {
      blocks
        ..add({'lane': 0, 'from': t, 'to': t + 30, 'label': 'Wi-Fi'})
        ..add({'lane': 0, 'from': t + 30, 'to': t + 70, 'label': first})
        ..add({'lane': 1, 'from': t + 10, 'to': t + 60, 'label': 'loop'})
        ..add({'lane': 1, 'from': t + 60, 'to': t + 85, 'label': second});
    }
  }
  return {
    'lanes': [
      {'name': one ? 'The core' : 'Core 0'},
      if (!one) {'name': 'Core 1'},
    ],
    'blocks': blocks,
    'span': 600,
    'unit': 'ms',
    'readouts': one
        ? [_readout('The core', 'Wi-Fi, $first, loop and $second in turn')]
        : [
            _readout('Core 0', 'Wi-Fi and $first'),
            _readout('Core 1', 'loop and $second'),
          ],
    'describe': one
        ? 'One core runs the Wi-Fi, the $first task, loop and the $second '
              'task in turn. Each runs until it waits, with vTaskDelay or a '
              'queue, and then the core runs the next. The gaps are idle time.'
        : 'Core 0 runs the Wi-Fi and the $first task, core 1 runs loop and '
              'the $second task. Each task runs until it waits, with '
              'vTaskDelay or a queue, and then the core runs another. The '
              'gaps are idle time.',
  };
}

String? _pinNote(BoardSpec b, int gpio) {
  final uses = b.usesOf(gpio);
  if (uses.contains(PinUse.flash)) return 'flash: never use';
  if (uses.contains(PinUse.strapping)) return 'boot pin: leave free';
  if (uses.contains(PinUse.usb)) return 'USB';
  if (uses.contains(PinUse.serial)) return 'USB serial';
  if (uses.contains(PinUse.inputOnly)) return 'input only';
  return null;
}

Map<String, Object?> _pinout(
  LessonSceneArgs a,
  BoardSpec board,
  String? circuit,
) {
  final lit = <int>{};
  final litRails = <String>{};
  var named = a.pins('pins');
  if (named.isEmpty && circuit != null) {
    final c = loadCircuit(circuit).circuit;
    named = [
      for (final n in c?.nets ?? const [])
        for (final p in n.pins)
          if (p.isBoard) p.pin,
    ].cast<String>();
  }
  for (final p in named) {
    final r = board.resolve(p);
    if (r == null) {
      return {'problem': '${board.name} has no pin $p.', 'describe': ''};
    }
    if (r.gpio != null) lit.add(r.gpio!);
    if (r.rail != null) litRails.add(r.rail!.name);
  }
  String kindOf(HeaderPin p) => switch (p.kind) {
    BoardPinKind.gpio => 'gpio',
    BoardPinKind.ground => 'ground',
    BoardPinKind.fiveVolt => 'fiveVolt',
    BoardPinKind.threeVolt => 'threeVolt',
    BoardPinKind.vin => 'vin',
    BoardPinKind.other => p.gpio == null ? 'other' : 'gpio',
  };
  bool railLit(HeaderPin p) => switch (p.kind) {
    BoardPinKind.ground => litRails.contains(Rail.ground.name),
    BoardPinKind.fiveVolt => litRails.contains(Rail.fiveVolt.name),
    BoardPinKind.threeVolt => litRails.contains(Rail.threeVolt.name),
    BoardPinKind.vin => litRails.contains(Rail.vin.name),
    _ => false,
  };
  final pins = [
    for (final p in board.header)
      {
        'label': p.label,
        'gpio': ?p.gpio,
        'kind': kindOf(p),
        'lit': (p.gpio != null && lit.contains(p.gpio)) || railLit(p),
        if (p.gpio != null) 'name': board.labelOf(p.gpio!),
        if (p.gpio != null) 'note': ?_pinNote(board, p.gpio!),
        if (p.gpio != null)
          'uses': [for (final u in board.usesOf(p.gpio!)) u.name],
      },
  ];
  final names = [for (final g in lit) board.labelOf(g)]..sort();
  final avoid = [
    for (final g in board.gpios)
      if (_pinNote(board, g) case final n?
          when n.contains('never') || n.contains('boot'))
        board.labelOf(g),
  ];
  return {
    'pins': pins,
    'lit': lit.toList()..sort(),
    'logicVolts': board.family.volts,
    'readouts': [
      _readout(
        'This lesson uses',
        names.isEmpty ? 'power only' : names.join(', '),
      ),
      _readout('Logic', voltsText(board.family.volts)),
      if (avoid.isNotEmpty) _readout('Leave alone', avoid.join(', ')),
    ],
    'describe':
        'The ${board.name}\'s pins at ${voltsText(board.family.volts)} logic. '
        '${names.isEmpty ? 'This lesson uses only its power pins.' : 'This lesson uses ${names.join(', ')}.'}'
        '${avoid.isEmpty ? '' : ' Leave ${avoid.join(', ')} alone: they are boot or flash pins.'}',
  };
}
