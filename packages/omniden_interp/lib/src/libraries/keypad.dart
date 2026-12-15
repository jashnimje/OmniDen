import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';

/// The Keypad library's scan and key list: rows pulled up, one column
/// driven low at a time, a 10 ms debounce and a 500 ms hold time.
class KeypadModel {
  KeypadModel(this.m, this.keymap, this.rows, this.cols);
  final Machine m;
  final List<int> keymap;
  final List<int> rows;
  final List<int> cols;
  int debounce = 10;
  int holdTime = 500;
  int startTime = 0;
  int holdTimer = 0;
  late final List<int> bitMap = List.filled(rows.length, 0);
  final keys = List.generate(10, (_) => _Key());

  static const idle = 0, pressed = 1, hold = 2, released = 3;

  void scan() {
    m.sync();
    final hal = m.hal;
    for (final r in rows) {
      hal.pinMode(r, PinMode.inputPullup);
    }
    for (var c = 0; c < cols.length; c++) {
      hal.pinMode(cols[c], PinMode.output);
      hal.digitalWrite(cols[c], false);
      for (var r = 0; r < rows.length; r++) {
        final closed = !hal.digitalRead(rows[r]);
        bitMap[r] = closed ? bitMap[r] | (1 << c) : bitMap[r] & ~(1 << c);
      }
      hal.digitalWrite(cols[c], true);
      hal.pinMode(cols[c], PinMode.input);
    }
  }

  bool getKeys() {
    var activity = false;
    final now = m.millis32;
    if (((now - startTime) & 0xFFFFFFFF) > debounce) {
      scan();
      activity = _updateList();
      startTime = m.millis32;
    }
    return activity;
  }

  bool _updateList() {
    for (final k in keys) {
      if (k.state == idle) {
        k.char = 0;
        k.code = -1;
        k.changed = false;
      }
    }
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < cols.length; c++) {
        final button = (bitMap[r] >> c) & 1 == 1;
        final code = r * cols.length + c;
        final ch = keymap[code];
        final idx = keys.indexWhere((k) => k.code == code);
        if (idx > -1) _next(keys[idx], button);
        if (idx == -1 && button) {
          for (final k in keys) {
            if (k.char == 0) {
              k.char = ch;
              k.code = code;
              k.state = idle;
              _next(k, button);
              break;
            }
          }
        }
      }
    }
    return keys.any((k) => k.changed);
  }

  void _next(_Key k, bool button) {
    k.changed = false;
    switch (k.state) {
      case idle:
        if (button) {
          _to(k, pressed);
          holdTimer = m.millis32;
        }
      case pressed:
        if (((m.millis32 - holdTimer) & 0xFFFFFFFF) > holdTime) {
          _to(k, hold);
        } else if (!button) {
          _to(k, released);
        }
      case hold:
        if (!button) _to(k, released);
      case released:
        _to(k, idle);
    }
  }

  void _to(_Key k, int s) {
    k.state = s;
    k.changed = true;
  }

  int getKey() {
    if (getKeys() && keys[0].changed && keys[0].state == pressed) {
      return keys[0].char;
    }
    return 0;
  }
}

class _Key {
  int char = 0;
  int code = -1;
  int state = KeypadModel.idle;
  bool changed = false;
}

KeypadModel _kp(Object? o) => o as KeypadModel;

List<int> _bytes(Object? p, int n) {
  final ptr = p as Ptr;
  return [for (var k = 0; k < n; k++) (ptr.plus(k).read(null) as int) & 0xFF];
}

/// Flattens a two-dimensional char array the way `(char*)keys` does.
List<Object?> _flatten(Object? v) {
  final out = <Object?>[];
  void walk(Object? x) {
    if (x is List) {
      for (final e in x) {
        walk(e);
      }
    } else {
      out.add(x);
    }
  }

  walk(v);
  return out;
}

final keypadClass = NativeClass(
  'Keypad',
  construct: (c) {
    c.need(5);
    final map = c.raw(0);
    final rp = c.raw(1), cp = c.raw(2);
    final nr = c.u8(3), nc = c.u8(4);
    final m = c.m;
    return Bound(c.t.void_, (s) {
      final r = nr(s) as int, k = nc(s) as int;
      final keys = _bytes(map(s), r * k);
      return KeypadModel(m, keys, _bytes(rp(s), r), _bytes(cp(s), k));
    });
  },
  methods: {
    'getKey': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.char, (s) => c.t.char.wrap(_kp(self(s)).getKey()));
    }),
    'waitForKey': NativeFn(waits: true, (c) {
      final self = c.selfEv;
      return Bound(c.t.char, (s) {
        final kp = _kp(self(s));
        kp.m.startWait(
          PollTask(kp.m, 1000, (t) {
            final k = kp.getKey();
            if (k == 0) return false;
            t.result = c.t.char.wrap(k);
            return true;
          }),
        );
        return null;
      });
    }),
    'getState': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) => _kp(self(s)).keys[0].state);
    }),
    'keyStateChanged': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _kp(self(s)).keys[0].changed ? 1 : 0);
    }),
    'isPressed': NativeFn((c) {
      final self = c.selfEv;
      final ch = c.u8(0);
      return Bound(c.t.bool_, (s) {
        final kp = _kp(self(s));
        final want = ch(s) as int;
        return kp.keys.any(
              (k) => k.char == want && k.state == KeypadModel.pressed,
            )
            ? 1
            : 0;
      });
    }),
    'setDebounceTime': NativeFn((c) {
      final self = c.selfEv;
      final v = c.uint(0);
      return voidCall(c, (s) {
        final x = v(s) as int;
        _kp(self(s)).debounce = x < 1 ? 1 : x;
      });
    }),
    'setHoldTime': NativeFn((c) {
      final self = c.selfEv;
      final v = c.uint(0);
      return voidCall(c, (s) => _kp(self(s)).holdTime = v(s) as int);
    }),
    'addEventListener': NativeFn(
      (c) => throw c.error(
        'Keypad.addEventListener is not supported by the offline interpreter. Call getKey() in loop() instead.',
      ),
    ),
  },
);

final keypadLibrary = Library(
  name: 'Keypad',
  headers: const ['Keypad.h'],
  macros: const {
    'NO_KEY': "'\\0'",
    'IDLE': '0',
    'PRESSED': '1',
    'HOLD': '2',
    'RELEASED': '3',
  },
  classes: [keypadClass],
  functions: {
    'makeKeymap': NativeFn((c) {
      c.need(1);
      final g = c.args[0].get;
      return Bound(PointerType(c.t.char), (s) => Ptr(_flatten(g(s)), 0));
    }),
  },
);
