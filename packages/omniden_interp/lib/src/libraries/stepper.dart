import '../errors.dart';
import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';

/// The Stepper library: `step` waits between steps with micros()
/// and drives the coil pins in the library's order.
class StepperModel {
  StepperModel(this.m, this.steps, this.pins);
  final Machine m;
  final int steps;
  final List<int> pins;
  int stepDelay = 0;
  int stepNumber = 0;
  int lastStep = 0;

  static const _four = [
    [1, 0, 1, 0],
    [0, 1, 1, 0],
    [0, 1, 0, 1],
    [1, 0, 0, 1],
  ];
  static const _two = [
    [0, 1],
    [1, 1],
    [1, 0],
    [0, 0],
  ];

  void drive(int phase) {
    final pattern = pins.length == 2 ? _two[phase] : _four[phase];
    m.sync();
    for (var k = 0; k < pins.length && k < pattern.length; k++) {
      m.hal.digitalWrite(pins[k], pattern[k] == 1);
    }
  }
}

class _StepTask extends WaitTask {
  _StepTask(this.st, this.left, this.forward) {
    wakeAt = st.m.hal.micros;
  }
  final StepperModel st;
  int left;
  final bool forward;

  @override
  bool wake(Machine m) {
    while (left > 0) {
      final now = m.hal.micros & 0xFFFFFFFF;
      final since = (now - st.lastStep) & 0xFFFFFFFF;
      if (since < st.stepDelay) {
        wakeAt = m.hal.micros + (st.stepDelay - since);
        return false;
      }
      st.lastStep = now;
      if (forward) {
        st.stepNumber++;
        if (st.stepNumber == st.steps) st.stepNumber = 0;
      } else {
        if (st.stepNumber == 0) st.stepNumber = st.steps;
        st.stepNumber--;
      }
      left--;
      st.drive(st.stepNumber % 4);
    }
    return true;
  }
}

StepperModel _st(Object? o) => o as StepperModel;

final stepperClass = NativeClass(
  'Stepper',
  construct: (c) {
    if (c.n != 3 && c.n != 5) {
      c.error('Stepper takes the steps per turn and 2 or 4 pins.');
    }
    final steps = c.int_(0);
    final pins = [for (var k = 1; k < c.n; k++) c.int_(k)];
    final m = c.m;
    return Bound(c.t.void_, (s) {
      final st = StepperModel(m, steps(s) as int, [
        for (final p in pins) p(s) as int,
      ]);
      for (final p in st.pins) {
        m.hal.pinMode(p, PinMode.output);
      }
      return st;
    });
  },
  methods: {
    'setSpeed': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final rpm = c.long(0);
      final loc = c.loc;
      return voidCall(c, (s) {
        final st = _st(self(s));
        final r = rpm(s) as int;
        if (r == 0 || st.steps == 0) {
          throw RuntimeFault(
            'Stepper.setSpeed(0) divides by zero, as on a real board.',
            loc,
          );
        }
        st.stepDelay = ((60 * 1000 * 1000 ~/ st.steps) ~/ r) & 0xFFFFFFFF;
      });
    }),
    'step': NativeFn(waits: true, (c) {
      c.need(1);
      final self = c.selfEv;
      final n = c.int_(0);
      return voidCall(c, (s) {
        final st = _st(self(s));
        final v = n(s) as int;
        if (v == 0) return;
        st.m.sync();
        st.m.startWait(_StepTask(st, v.abs(), v > 0));
      });
    }),
    'version': NativeFn((c) => Bound(c.t.int_, (_) => 5)),
  },
);

final stepperLibrary = Library(
  name: 'Stepper',
  headers: const ['Stepper.h'],
  classes: [stepperClass],
);
