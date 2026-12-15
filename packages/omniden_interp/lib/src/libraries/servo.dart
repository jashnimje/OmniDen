import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';

/// One Servo object, following the AVR Servo library's arithmetic: the
/// limits are kept in 4 us steps and angles go through `map`.
class ServoModel {
  ServoModel(this.m);
  final Machine m;
  int pin = -1;
  int minSteps = 0;
  int maxSteps = 0;
  int us = 1500;
  bool get attached => pin >= 0;

  int get servoMin => 544 - minSteps * 4;
  int get servoMax => 2400 - maxSteps * 4;

  void attach(int p, int min, int max) {
    pin = p;
    minSteps = ((544 - min) ~/ 4).toSigned(8);
    maxSteps = ((2400 - max) ~/ 4).toSigned(8);
    m.sync();
    m.hal.pinMode(p, PinMode.output);
    m.hal.pulseTrain(p, us, 20000);
  }

  void writeMicros(int value) {
    if (value < servoMin) {
      value = servoMin;
    } else if (value > servoMax) {
      value = servoMax;
    }
    us = value;
    if (attached) {
      m.sync();
      m.hal.pulseTrain(pin, us, 20000);
    }
  }

  void write(int value) {
    if (value < 544) {
      if (value < 0) value = 0;
      if (value > 180) value = 180;
      value = _map(value, 0, 180, servoMin, servoMax);
    }
    writeMicros(value);
  }

  int read() => attached ? _map(us + 1, servoMin, servoMax, 0, 180) : 0;
}

int _map(int x, int a, int b, int c, int d) =>
    ((x - a) * (d - c) ~/ (b - a) + c).toSigned(32);

ServoModel _sv(Object? o) => o as ServoModel;

final servoClass = NativeClass(
  'Servo',
  construct: (c) {
    c.need(0);
    final m = c.m;
    return Bound(c.t.void_, (_) => ServoModel(m));
  },
  methods: {
    'attach': NativeFn((c) {
      c.need(1, 3);
      final self = c.selfEv;
      final pin = c.int_(0);
      final lo = c.intOr(1, 544, c.t.int_);
      final hi = c.intOr(2, 2400, c.t.int_);
      return Bound(c.t.uchar, (s) {
        _sv(self(s)).attach(pin(s) as int, lo(s) as int, hi(s) as int);
        return 0;
      });
    }),
    'detach': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) {
        final sv = _sv(self(s));
        if (sv.attached) {
          sv.m.sync();
          sv.m.hal.pulseTrain(sv.pin, 0, 0);
        }
        sv.pin = -1;
      });
    }),
    'write': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.int_(0);
      return voidCall(c, (s) => _sv(self(s)).write(v(s) as int));
    }),
    'writeMicroseconds': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.int_(0);
      return voidCall(c, (s) => _sv(self(s)).writeMicros(v(s) as int));
    }),
    'read': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) => _sv(self(s)).read());
    }),
    'readMicroseconds': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) {
        final sv = _sv(self(s));
        return sv.attached ? sv.us : 0;
      });
    }),
    'attached': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _sv(self(s)).attached ? 1 : 0);
    }),
    'setPeriodHertz': NativeFn((c) => voidCall(c, (_) {})),
  },
);

final servoLibrary = Library(
  name: 'Servo',
  headers: const ['Servo.h', 'ESP32Servo.h'],
  classes: [servoClass],
);
