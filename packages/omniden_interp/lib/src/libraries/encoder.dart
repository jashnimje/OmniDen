import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';

/// Rotary encoders: the Encoder library (Uno, ESP8266) and ESP32Encoder.
/// Both count the quadrature edges of two pins through the HAL's pin
/// interrupts, with the step table Encoder.h uses, so turning a simulated
/// encoder moves the count as it does on the board.

/// The change to the count for each (old A, old B, new A, new B), as
/// Encoder.h's update() has it.
int _step(int s) => switch (s) {
  0 || 5 || 10 || 15 => 0,
  1 || 7 || 8 || 14 => 1,
  2 || 4 || 11 || 13 => -1,
  3 || 12 => 2,
  _ => -2,
};

class EncoderModel {
  EncoderModel(this.m);
  final Machine m;
  int a = -1;
  int b = -1;
  int state = 0;
  int position = 0;

  /// Counts per full cycle the hardware keeps: 4 in full quad, 2 in half
  /// quad, 1 on a single edge. Encoder.h keeps all 4.
  int edges = 4;
  bool paused = false;
  bool interrupts = true;

  int _pins() =>
      (m.hal.digitalRead(a) ? 1 : 0) | (m.hal.digitalRead(b) ? 2 : 0);

  void attach(int pinA, int pinB, PinMode pull, {required bool irq}) {
    a = pinA;
    b = pinB;
    m.sync();
    m.hal.pinMode(a, pull);
    m.hal.pinMode(b, pull);
    state = _pins();
    interrupts = irq;
    if (irq) {
      m.hal.attachInterrupt(a, InterruptMode.change, update);
      m.hal.attachInterrupt(b, InterruptMode.change, update);
    }
  }

  void update() {
    if (a < 0) return;
    final s = (state & 3) | (_pins() << 2);
    state = s >> 2;
    if (paused) return;
    position += _step(s);
  }

  /// The count in the hardware's units: a quarter, a half or all of the
  /// edge count.
  int get count => switch (edges) {
    1 => position ~/ 4,
    2 => position ~/ 2,
    _ => position,
  };

  set count(int v) => position = switch (edges) {
    1 => v * 4,
    2 => v * 2,
    _ => v,
  };

  int read() {
    if (!interrupts) {
      m.sync();
      update();
    }
    return position;
  }
}

EncoderModel _e(Object? o) => o as EncoderModel;

final encoderClass = NativeClass(
  'Encoder',
  construct: (c) {
    c.need(2);
    final a = c.u8(0), b = c.u8(1);
    final m = c.m;
    return Bound(c.t.void_, (s) {
      final pa = a(s) as int, pb = b(s) as int;
      final ip = m.board.interruptPins;
      // On the Uno only pins 2 and 3 have interrupts; on other pins the
      // library looks at the pins when the sketch reads the count.
      final irq = ip == null || (ip.contains(pa) && ip.contains(pb));
      return EncoderModel(m)..attach(pa, pb, PinMode.inputPullup, irq: irq);
    });
  },
  methods: {
    'read': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.long, (s) => _e(self(s)).read().toSigned(32));
    }),
    'write': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.long(0);
      return voidCall(c, (s) => _e(self(s)).position = v(s) as int);
    }),
    'readAndReset': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.long, (s) {
        final e = _e(self(s));
        final v = e.read();
        e.position = 0;
        return v.toSigned(32);
      });
    }),
  },
);

const _pullUp = 0, _pullDown = 1;

/// ESP32Encoder::useInternalWeakPullResistors and the puType names.
final _esp32EncoderVariables =
    <String, (CType Function(Types t), Object? Function())>{
      'ESP32Encoder::useInternalWeakPullResistors': ((t) => t.int_, () => 1),
      'puType::up': ((t) => t.int_, () => _pullUp),
      'puType::down': ((t) => t.int_, () => _pullDown),
      'puType::none': ((t) => t.int_, () => 2),
    };

NativeFn _attachEsp(int edges) => NativeFn((c) {
  c.need(2);
  final self = c.selfEv;
  final a = c.int_(0), b = c.int_(1);
  final pullOf = c.compiler.globalReader(
    'ESP32Encoder::useInternalWeakPullResistors',
  );
  return voidCall(c, (s) {
    final mode = switch (pullOf?.call(s)) {
      _pullUp => PinMode.inputPullup,
      _pullDown => PinMode.inputPulldown,
      _ => PinMode.input,
    };
    final e = _e(self(s))..edges = edges;
    e.attach(a(s) as int, b(s) as int, mode, irq: true);
  });
});

final esp32EncoderClass = NativeClass(
  'ESP32Encoder',
  construct: (c) {
    final m = c.m;
    return Bound(c.t.void_, (_) => EncoderModel(m));
  },
  methods: {
    'attachFullQuad': _attachEsp(4),
    'attachHalfQuad': _attachEsp(2),
    'attachSingleEdge': _attachEsp(1),
    'getCount': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.llong, (s) => _e(self(s)).count);
    }),
    'getCountRaw': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.llong, (s) => _e(self(s)).count);
    }),
    'clearCount': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.llong, (s) {
        _e(self(s)).position = 0;
        return 0;
      });
    }),
    'setCount': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.arg(0, c.t.llong);
      return voidCall(c, (s) => _e(self(s)).count = v(s) as int);
    }),
    'pauseCount': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.llong, (s) {
        _e(self(s)).paused = true;
        return 0;
      });
    }),
    'resumeCount': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.llong, (s) {
        _e(self(s)).paused = false;
        return 0;
      });
    }),
    'setFilter': NativeFn((c) => voidCall(c, (_) {})),
    'isAttached': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _e(self(s)).a >= 0 ? 1 : 0);
    }),
    'detach': NativeFn((c) {
      final self = c.selfEv;
      final m = c.m;
      return voidCall(c, (s) {
        final e = _e(self(s));
        if (e.a < 0) return;
        m.hal.detachInterrupt(e.a);
        m.hal.detachInterrupt(e.b);
        e.a = -1;
      });
    }),
  },
);

final encoderLibrary = Library(
  name: 'Encoder',
  headers: const ['Encoder.h'],
  classes: [encoderClass],
);

final esp32EncoderLibrary = Library(
  name: 'ESP32Encoder',
  headers: const ['ESP32Encoder.h'],
  classes: [esp32EncoderClass],
  variables: _esp32EncoderVariables,
);
