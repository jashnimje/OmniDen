/// How a finished project's board joins the home on the Omni Den firmware:
/// each part on the circuit the firmware runs, on the board pin the circuit
/// wires it to, read from the same nets the workbench works out.
library;

import 'package:omniden_sim/omniden_sim.dart' show boardById;

/// What the firmware does with a part kind on one pin: the pin's mode
/// (`board.pins`), the part it is, and which of the part's pins carries
/// the signal (any pin when empty).
typedef _PinPlan = ({String mode, String? kind, List<String> signal});

/// What each part the firmware runs on a pin is called.
const _kindWords = {
  'motion': 'Motion sensor',
  'button': 'Button',
  'contact': 'Door contact',
  'relay': 'Relay',
  'buzzer': 'Buzzer',
  'led': 'LED',
  'servo': 'Servo',
  'light': 'Light sensor',
};

/// A pin with no part kind, by what it does.
const _modeWords = {
  'adc': 'A reading',
  'in': 'An input',
  'in_pullup': 'An input',
  'out': 'A switch',
};

const Map<String, _PinPlan> _pinPlans = {
  'pir': (mode: 'in', kind: 'motion', signal: ['out']),
  'button': (mode: 'in_pullup', kind: 'button', signal: []),
  'relay_module': (mode: 'out', kind: 'relay', signal: ['in']),
  'buzzer': (mode: 'out', kind: 'buzzer', signal: []),
  'led': (mode: 'out', kind: 'led', signal: []),
  'servo': (mode: 'servo', kind: 'servo', signal: ['signal']),
  'light_sensor': (mode: 'adc', kind: 'light', signal: []),
  'knob': (mode: 'adc', kind: null, signal: ['wiper']),
};

/// The peripherals the firmware runs on a data pin, set up from the
/// board's page with `board.periph`, by part kind.
const Map<String, ({String type, List<String> signal})> _periphPlans = {
  'dht22': (type: 'dht22', signal: ['data']),
  'ds18b20': (type: 'ds18b20', signal: ['dq']),
  'led_strip': (type: 'ws2812', signal: ['din']),
  'bme280': (type: 'bme280', signal: []),
};

/// One part on one board pin.
class HomePin {
  const HomePin({
    required this.part,
    required this.name,
    required this.pin,
    required this.gpio,
    required this.mode,
    this.kind,
    this.label,
  });

  /// The part's id on the circuit, and the name the pin gets on the board.
  final String part;
  final String name;

  /// The board pin as printed (`D5`), and its GPIO number.
  final String pin;
  final int gpio;
  final String mode;
  final String? kind;

  /// The part's label on the circuit, such as Red LED.
  final String? label;

  /// What it is and where, as a person says it: "LED on pin D9".
  String get words =>
      '${_kindWords[kind] ?? _modeWords[mode] ?? mode} on pin $pin';

  Map<String, Object?> toJson() => {
    'part': part,
    'name': name,
    'pin': pin,
    'gpio': gpio,
    'mode': mode,
    'kind': ?kind,
    'label': ?label,
    'words': words,
  };
}

/// What joining the home sets up, and what it leaves for the maker.
class HomePlan {
  const HomePlan({
    required this.board,
    required this.pins,
    required this.peripherals,
    required this.left,
  });

  final String board;
  final List<HomePin> pins;

  /// Sensors and strips the firmware runs, as `{part, type, pin?}`, set up
  /// on the board's own page.
  final List<Map<String, Object?>> peripherals;

  /// Parts it does not set up, each with why.
  final List<Map<String, Object?>> left;

  /// The pins as `board.pins` takes them.
  Map<String, Object?> pinsJson() => {
    for (final p in pins)
      p.name: {'pin': p.gpio, 'mode': p.mode, 'kind': ?p.kind},
  };

  Map<String, Object?> toJson() => {
    'board': board,
    'firmware': _firmwareBoards.contains(board),
    'pins': [for (final p in pins) p.toJson()],
    'boardPins': pinsJson(),
    'peripherals': peripherals,
    'left': left,
  };
}

/// The boards the one Omni Den firmware runs on.
const _firmwareBoards = {
  'esp32',
  'esp32s3',
  'esp32c3',
  'esp8266',
  'd1_mini',
  'pico_w',
  'pico2_w',
  'uno',
  'nano',
};

String _slug(String text) {
  final s = text
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  if (s.isEmpty || !RegExp('^[a-z]').hasMatch(s)) return 'part_$s';
  return s;
}

/// The plan for [circuit], a circuit as `sim.show` gives it (`board`,
/// `file` with its parts, and `nets` as lists of `owner.pin`).
HomePlan homePlanOf(Map<String, Object?> circuit) {
  final board = '${circuit['board']}';
  final spec = boardById(board);
  final file = (circuit['file'] as Map?)?.cast<String, Object?>() ?? const {};
  final parts = [
    for (final p in (file['parts'] as List? ?? const []))
      (p as Map).cast<String, Object?>(),
  ];
  final nets = [
    for (final n in (circuit['nets'] as List? ?? const []))
      [for (final pin in ((n as Map)['pins'] as List? ?? const [])) '$pin'],
  ];
  final kindOf = {for (final p in parts) '${p['id']}': '${p['kind']}'};

  List<String> netOf(String ref) =>
      nets.where((n) => n.contains(ref)).firstOrNull ?? const [];

  /// The board pin [ref] reaches: in its own net, or across one resistor.
  (String, int)? boardPinOf(String ref) {
    (String, int)? gpioIn(List<String> net) {
      for (final r in net) {
        if (!r.startsWith('board.')) continue;
        final name = r.substring(6);
        final gpio = spec?.resolve(name)?.gpio;
        if (gpio != null) return (name, gpio);
      }
      return null;
    }

    final net = netOf(ref);
    final direct = gpioIn(net);
    if (direct != null) return direct;
    for (final r in net) {
      final dot = r.indexOf('.');
      if (dot < 0) continue;
      final owner = r.substring(0, dot);
      if (kindOf[owner] != 'resistor' || owner == ref.split('.').first) {
        continue;
      }
      final other = r.endsWith('.a') ? '$owner.b' : '$owner.a';
      final across = gpioIn(netOf(other));
      if (across != null) return across;
    }
    return null;
  }

  (String, int)? signalOf(String id, List<String> signal) {
    final pins = signal.isNotEmpty
        ? signal
        : {
            for (final n in nets)
              for (final r in n)
                if (r.startsWith('$id.')) r.substring(id.length + 1),
          }.toList();
    for (final pin in pins) {
      final found = boardPinOf('$id.$pin');
      if (found != null) return found;
    }
    return null;
  }

  final pins = <HomePin>[];
  final peripherals = <Map<String, Object?>>[];
  final left = <Map<String, Object?>>[];
  final names = <String>{};
  final usedGpio = <int>{};
  for (final p in parts) {
    final id = '${p['id']}';
    final kind = '${p['kind']}';
    final label = p['label'] as String?;
    if (kind == 'resistor' || kind == 'diode') continue;
    if (_pinPlans[kind] case final plan?) {
      final found = signalOf(id, plan.signal);
      if (found == null) {
        left.add({'part': id, 'why': 'it is not wired to a board pin'});
        continue;
      }
      final (pin, gpio) = found;
      if (!usedGpio.add(gpio)) {
        left.add({'part': id, 'why': 'its pin $pin is taken by another part'});
        continue;
      }
      var name = _slug(label ?? id);
      var n = 2;
      while (!names.add(name)) {
        name = '${_slug(label ?? id)}_${n++}';
      }
      pins.add(
        HomePin(
          part: id,
          name: name,
          pin: pin,
          gpio: gpio,
          mode: plan.mode,
          kind: plan.kind,
          label: label,
        ),
      );
    } else if (_periphPlans[kind] case final plan?) {
      final found = plan.signal.isEmpty ? null : signalOf(id, plan.signal);
      peripherals.add({
        'part': id,
        'type': plan.type,
        if (found != null) 'pin': found.$1,
        if (found != null) 'gpio': found.$2,
      });
    } else {
      left.add({
        'part': id,
        'why': 'the Omni Den firmware does not run a $kind on its own',
      });
    }
  }
  return HomePlan(
    board: board,
    pins: pins,
    peripherals: peripherals,
    left: left,
  );
}
