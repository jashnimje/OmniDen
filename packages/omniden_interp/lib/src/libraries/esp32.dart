import '../board.dart';
import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';

/// The ESP32 family's own hardware calls, which its core puts in every
/// sketch: LEDC PWM, the DAC, the touch pins, the ADC's attenuation and
/// millivolts, deep and light sleep, and the `ESP` object. The ESP8266's
/// `ESP` object is here too.

// ------------------------------------------------------------------ LEDC

/// The LEDC clock the core divides down: 80 MHz.
const _ledcClockHz = 80000000;

class _LedcChannel {
  _LedcChannel(this.frequency, this.bits, {required this.legacy});
  int frequency;
  int bits;
  int duty = 0;
  final Set<int> pins = {};

  /// Set up with the 2.x `ledcSetup`, so `ledcWrite` names this channel.
  final bool legacy;
}

class _Ledc {
  final Map<int, _LedcChannel> channels = {};

  /// The channel each pin is attached to.
  final Map<int, int> pinChannel = {};

  /// analogWrite's frequency and resolution, for pins it attaches.
  int analogFrequency = 1000;
  int analogBits = 8;
}

_Ledc _ledc(Machine m) =>
    m.libraryState.putIfAbsent(_Ledc, () => _Ledc()) as _Ledc;

/// The timers a channel can share: four per group, and the ESP32 has two
/// groups of eight channels. Channels on one timer share its frequency and
/// resolution, so a ninth combination on the ESP32 (fifth on the S3 and C3)
/// cannot be had.
bool _timerFree(Board b, _Ledc l, int channel, int freq, int bits) {
  final groupOf = b.id == 'esp32' ? (int ch) => ch ~/ 8 : (int _) => 0;
  final timers = <(int, int)>{
    for (final e in l.channels.entries)
      if (e.key != channel && groupOf(e.key) == groupOf(channel))
        (e.value.frequency, e.value.bits),
  };
  return timers.contains((freq, bits)) || timers.length < 4;
}

/// Whether [freq] at [bits] fits: the core refuses a resolution of 0 or
/// past the chip's widest, and a frequency the clock cannot divide down to.
bool _ledcFits(Board b, int freq, int bits) {
  if (freq <= 0 || bits <= 0 || bits > b.ledc.$2) return false;
  return freq * (1 << bits) <= _ledcClockHz;
}

/// The duty the hardware gets: all bits set is fully on, as the core makes
/// it.
int _hwDuty(_LedcChannel ch) {
  final max = (1 << ch.bits) - 1;
  return ch.duty >= max && max != 1 ? max + 1 : ch.duty;
}

void _ledcApply(Machine m, _LedcChannel ch, [int? onlyPin]) {
  m.sync();
  for (final pin in ch.pins) {
    if (onlyPin != null && pin != onlyPin) continue;
    m.hal.ledcWrite(pin, ch.frequency, ch.bits, _hwDuty(ch));
  }
}

/// ledcAttachChannel: false when the channel, frequency or resolution is
/// refused or the pin is attached already.
bool _attach(Machine m, int pin, int freq, int bits, int channel) {
  final b = m.board;
  final l = _ledc(m);
  if (channel < 0 || channel >= b.ledc.$1) return false;
  if (l.pinChannel.containsKey(pin)) return false;
  var ch = l.channels[channel];
  if (ch == null) {
    if (!_ledcFits(b, freq, bits) || !_timerFree(b, l, channel, freq, bits)) {
      return false;
    }
    ch = l.channels[channel] = _LedcChannel(freq, bits, legacy: false);
  }
  ch.pins.add(pin);
  l.pinChannel[pin] = channel;
  _ledcApply(m, ch, pin);
  return true;
}

int _freeChannel(Machine m) {
  final l = _ledc(m);
  for (var ch = 0; ch < m.board.ledc.$1; ch++) {
    if (!l.channels.containsKey(ch)) return ch;
  }
  return -1;
}

bool _detach(Machine m, int pin) {
  final l = _ledc(m);
  final channel = l.pinChannel.remove(pin);
  if (channel == null) return false;
  final ch = l.channels[channel]!;
  ch.pins.remove(pin);
  if (ch.pins.isEmpty && !ch.legacy) l.channels.remove(channel);
  m.sync();
  m.hal.ledcWrite(pin, 0, ch.bits, 0);
  return true;
}

/// The channel `ledcWrite(x, ...)` means: the 3.x core takes a pin, the
/// 2.x core a channel set up with ledcSetup.
_LedcChannel? _byPinOrChannel(Machine m, int x) {
  final l = _ledc(m);
  final viaPin = l.pinChannel[x];
  if (viaPin != null) return l.channels[viaPin];
  final ch = l.channels[x];
  return ch != null && ch.legacy ? ch : null;
}

/// analogWrite on the ESP32 family goes through LEDC, as the 3.x core's
/// does: the first write attaches the pin at analogWrite's frequency and
/// resolution.
void esp32AnalogWrite(Machine m, int pin, int value) {
  final l = _ledc(m);
  if (!l.pinChannel.containsKey(pin)) {
    final ch = _freeChannel(m);
    if (ch < 0 || !_attach(m, pin, l.analogFrequency, l.analogBits, ch)) {
      return;
    }
  }
  final ch = l.channels[l.pinChannel[pin]!]!;
  ch.duty = value & 0xFFFFFFFF;
  _ledcApply(m, ch);
}

/// analogWriteResolution on the ESP32 family: for one attached pin, or
/// for the pins analogWrite attaches from now on.
void esp32AnalogResolution(Machine m, int? pin, int bits) {
  final l = _ledc(m);
  final ch = pin == null ? null : _byPinOrChannel(m, pin);
  if (ch != null) {
    if (!_ledcFits(m.board, ch.frequency, bits)) return;
    ch.bits = bits;
    _ledcApply(m, ch);
  }
  l.analogBits = bits;
}

/// The note frequencies of octave 8, as the core's ledcWriteNote has them.
const _noteBase = [
  4186,
  4435,
  4699,
  4978,
  5274,
  5588,
  5920,
  6272,
  6645,
  7040,
  7459,
  7902,
];

int _writeTone(Machine m, int pin, int freq) {
  final ch = _byPinOrChannel(m, pin);
  if (ch == null) return 0;
  if (freq == 0) {
    ch.duty = 0;
    _ledcApply(m, ch);
    return 0;
  }
  if (!_ledcFits(m.board, freq, 10)) return 0;
  ch
    ..frequency = freq
    ..bits = 10
    ..duty = 0x1FF;
  _ledcApply(m, ch);
  return freq;
}

NativeFn _f(NativeBind bind, {bool waits = false}) =>
    NativeFn(bind, waits: waits);

final Map<String, NativeFn> _ledcFunctions = {
  'ledcAttach': _f((c) {
    c.need(3);
    final pin = c.u8(0), freq = c.ulong(1), bits = c.u8(2);
    final m = c.m;
    return Bound(c.t.bool_, (s) {
      final ch = _freeChannel(m);
      if (ch < 0) return 0;
      return _attach(m, pin(s) as int, freq(s) as int, bits(s) as int, ch)
          ? 1
          : 0;
    });
  }),
  'ledcAttachChannel': _f((c) {
    c.need(4);
    final pin = c.u8(0), freq = c.ulong(1), bits = c.u8(2), ch = c.u8(3);
    final m = c.m;
    return Bound(
      c.t.bool_,
      (s) =>
          _attach(
            m,
            pin(s) as int,
            freq(s) as int,
            bits(s) as int,
            ch(s) as int,
          )
          ? 1
          : 0,
    );
  }),
  'ledcWrite': _f((c) {
    c.need(2);
    final x = c.u8(0), duty = c.ulong(1);
    final m = c.m;
    return Bound(c.t.bool_, (s) {
      final ch = _byPinOrChannel(m, x(s) as int);
      if (ch == null) return 0;
      ch.duty = duty(s) as int;
      _ledcApply(m, ch);
      return 1;
    });
  }),
  'ledcWriteChannel': _f((c) {
    c.need(2);
    final x = c.u8(0), duty = c.ulong(1);
    final m = c.m;
    return Bound(c.t.bool_, (s) {
      final ch = _ledc(m).channels[x(s) as int];
      if (ch == null) return 0;
      ch.duty = duty(s) as int;
      _ledcApply(m, ch);
      return 1;
    });
  }),
  'ledcRead': _f((c) {
    c.need(1);
    final x = c.u8(0);
    final m = c.m;
    return Bound(c.t.ulong, (s) => _byPinOrChannel(m, x(s) as int)?.duty ?? 0);
  }),
  'ledcReadFreq': _f((c) {
    c.need(1);
    final x = c.u8(0);
    final m = c.m;
    return Bound(
      c.t.ulong,
      (s) => _byPinOrChannel(m, x(s) as int)?.frequency ?? 0,
    );
  }),
  'ledcWriteTone': _f((c) {
    c.need(2);
    final pin = c.u8(0), freq = c.ulong(1);
    final m = c.m;
    return Bound(
      c.t.ulong,
      (s) => _writeTone(m, pin(s) as int, freq(s) as int),
    );
  }),
  'ledcWriteNote': _f((c) {
    c.need(3);
    final pin = c.u8(0), note = c.int_(1), octave = c.u8(2);
    final m = c.m;
    return Bound(c.t.ulong, (s) {
      final n = note(s) as int, o = octave(s) as int;
      if (o > 8 || n < 0 || n >= 12) return 0;
      return _writeTone(m, pin(s) as int, _noteBase[n] ~/ (1 << (8 - o)));
    });
  }),
  'ledcChangeFrequency': _f((c) {
    c.need(3);
    final pin = c.u8(0), freq = c.ulong(1), bits = c.u8(2);
    final m = c.m;
    return Bound(c.t.ulong, (s) {
      final ch = _byPinOrChannel(m, pin(s) as int);
      final f = freq(s) as int, r = bits(s) as int;
      if (ch == null || !_ledcFits(m.board, f, r)) return 0;
      ch
        ..frequency = f
        ..bits = r;
      _ledcApply(m, ch);
      return f;
    });
  }),
  'ledcDetach': _f((c) {
    c.need(1);
    final pin = c.u8(0);
    final m = c.m;
    return Bound(c.t.bool_, (s) => _detach(m, pin(s) as int) ? 1 : 0);
  }),
  // The 2.x core's channel API.
  'ledcSetup': _f((c) {
    c.need(3);
    final ch = c.u8(0), freq = c.ulong(1), bits = c.u8(2);
    final m = c.m;
    return Bound(c.t.ulong, (s) {
      final channel = ch(s) as int, f = freq(s) as int, r = bits(s) as int;
      final b = m.board;
      final l = _ledc(m);
      if (channel >= b.ledc.$1 ||
          !_ledcFits(b, f, r) ||
          !_timerFree(b, l, channel, f, r)) {
        return 0;
      }
      final old = l.channels[channel];
      final next = l.channels[channel] = _LedcChannel(f, r, legacy: true);
      if (old != null) next.pins.addAll(old.pins);
      _ledcApply(m, next);
      return f;
    });
  }),
  'ledcAttachPin': _f((c) {
    c.need(2);
    final pin = c.u8(0), ch = c.u8(1);
    final m = c.m;
    return voidCall(c, (s) {
      final l = _ledc(m);
      final channel = l.channels[ch(s) as int];
      if (channel == null) return;
      final p = pin(s) as int;
      _detach(m, p);
      channel.pins.add(p);
      l.pinChannel[p] = ch(s) as int;
      _ledcApply(m, channel, p);
    });
  }),
  'ledcDetachPin': _f((c) {
    c.need(1);
    final pin = c.u8(0);
    final m = c.m;
    return voidCall(c, (s) => _detach(m, pin(s) as int));
  }),
  'analogWriteFrequency': _f((c) {
    c.need(1, 2);
    final pin = c.n == 2 ? c.u8(0) : null;
    final freq = c.ulong(c.n - 1);
    final m = c.m;
    return voidCall(c, (s) {
      final l = _ledc(m);
      final f = freq(s) as int;
      final p = pin == null ? null : pin(s) as int;
      final ch = p == null ? null : _byPinOrChannel(m, p);
      if (ch != null) {
        if (!_ledcFits(m.board, f, l.analogBits)) return;
        ch.frequency = f;
        _ledcApply(m, ch);
      }
      l.analogFrequency = f;
    });
  }),
};

// ------------------------------------------------------ DAC, touch, ADC

class _Touch {
  final Map<int, (CompiledFunction, int, Object?, bool)> isr = {};
  final Map<int, bool> touched = {};
  int lastCheckUs = -1 << 40;

  /// Touch wake thresholds set with touchSleepWakeUpEnable, by pin.
  final Map<int, int> wake = {};

  /// The check on the machine's clock, once an interrupt is attached.
  void Function()? hook;
}

_Touch _touch(Machine m) =>
    m.libraryState.putIfAbsent(_Touch, () => _Touch()) as _Touch;

/// Whether a reading counts as a touch: on the ESP32 it falls below the
/// threshold, on the S3 it rises above it.
bool _isTouch(Board b, int value, int threshold) =>
    b.id == 'esp32s3' ? value > threshold : value < threshold;

/// Looks at the touch pins with an interrupt once a millisecond of
/// simulated time, and fires each on the move into a touch.
void _checkTouch(Machine m) {
  final t = _touch(m);
  final now = m.hal.micros;
  if (now - t.lastCheckUs < 1000) return;
  t.lastCheckUs = now;
  for (final e in t.isr.entries.toList()) {
    final (fn, threshold, arg, withArg) = e.value;
    final on = _isTouch(m.board, m.hal.touchRead(e.key), threshold);
    final was = t.touched[e.key] ?? false;
    t.touched[e.key] = on;
    if (on && !was) {
      m.interrupt(fn, args: withArg ? [arg] : const []);
    }
  }
}

int _touchPin(Board b, int pin) => b.touchPins.containsValue(pin) ? pin : -1;

final Map<String, NativeFn> _dacFunctions = {
  'dacWrite': _f((c) {
    c.need(2);
    final pin = c.u8(0), v = c.u8(1);
    final m = c.m;
    return voidCall(c, (s) {
      final p = pin(s) as int;
      if (!m.board.dacPins.contains(p)) return;
      m.sync();
      m.hal.dacWrite(p, v(s) as int);
    });
  }),
  'dacDisable': _f((c) {
    c.need(1);
    final pin = c.u8(0);
    final m = c.m;
    return voidCall(c, (s) {
      final p = pin(s) as int;
      if (!m.board.dacPins.contains(p)) return;
      m.sync();
      m.hal.pinMode(p, PinMode.input);
    });
  }),
};

NativeFn _touchAttach({required bool withArg}) => _f((c) {
  c.need(withArg ? 4 : 3);
  final pin = c.u8(0);
  final fn = c.function(1);
  final arg = withArg ? c.raw(2) : null;
  final threshold = c.ulong(withArg ? 3 : 2);
  final m = c.m;
  return voidCall(c, (s) {
    final p = _touchPin(m.board, pin(s) as int);
    if (p < 0) return;
    final t = _touch(m);
    t.isr[p] = (fn, threshold(s) as int, arg?.call(s), withArg);
    t.touched[p] = false;
    if (t.hook == null) {
      t.hook = () => _checkTouch(m);
      m.timeHooks.add(t.hook!);
    }
  });
});

final Map<String, NativeFn> _touchFunctions = {
  'touchRead': _f((c) {
    c.need(1);
    final pin = c.u8(0);
    final m = c.m;
    final ty = c.board.id == 'esp32s3' ? c.t.ulong : c.t.ushort;
    return Bound(ty, (s) {
      final p = _touchPin(m.board, pin(s) as int);
      if (p < 0) return 0;
      m.sync();
      return m.hal.touchRead(p) & ty.mask;
    });
  }),
  'touchAttachInterrupt': _touchAttach(withArg: false),
  'touchAttachInterruptArg': _touchAttach(withArg: true),
  'touchDetachInterrupt': _f((c) {
    c.need(1);
    final pin = c.u8(0);
    final m = c.m;
    return voidCall(c, (s) => _touch(m).isr.remove(pin(s) as int));
  }),
  'touchInterruptGetLastStatus': _f((c) {
    c.need(1);
    final pin = c.u8(0);
    final m = c.m;
    return Bound(
      c.t.bool_,
      (s) => (_touch(m).touched[pin(s) as int] ?? false) ? 1 : 0,
    );
  }),
  'touchSetCycles': _f((c) => voidCall(c, (_) {})),
  'touchSleepWakeUpEnable': _f((c) {
    c.need(2);
    final pin = c.u8(0), threshold = c.ulong(1);
    final m = c.m;
    return voidCall(c, (s) {
      final p = _touchPin(m.board, pin(s) as int);
      if (p >= 0) _touch(m).wake[p] = threshold(s) as int;
    });
  }),
};

final Map<String, NativeFn> _adcFunctions = {
  'analogSetAttenuation': _f((c) {
    c.need(1);
    final a = c.u8(0);
    final m = c.m;
    return voidCall(c, (s) => m.hal.analogSetAttenuation(-1, a(s) as int));
  }),
  'analogSetPinAttenuation': _f((c) {
    c.need(2);
    final pin = c.u8(0), a = c.u8(1);
    final m = c.m;
    return voidCall(
      c,
      (s) => m.hal.analogSetAttenuation(pin(s) as int, a(s) as int),
    );
  }),
  'analogSetClockDiv': _f((c) => voidCall(c, (_) {})),
  'adcAttachPin': _f((c) => Bound(c.t.bool_, (_) => 1)),
};

// ------------------------------------------------------------------ sleep

class _Sleep {
  int? timerUs;
  int? ext0Pin;
  bool ext0Level = true;
  int ext1Mask = 0;
  bool ext1AnyHigh = true;
  bool touch = false;

  /// The cause of the last light sleep's wake, once there was one.
  int? lightCause;
}

_Sleep _sleep(Machine m) =>
    m.libraryState.putIfAbsent(_Sleep, () => _Sleep()) as _Sleep;

SleepWake _wakeOf(Machine m) {
  final st = _sleep(m);
  return SleepWake(
    timerUs: st.timerUs,
    ext0Pin: st.ext0Pin,
    ext0Level: st.ext0Level,
    ext1Mask: st.ext1Mask,
    ext1AnyHigh: st.ext1AnyHigh,
    touchPins: st.touch ? Map.of(_touch(m).wake) : const {},
  );
}

/// Deep sleep: tells the HAL, then waits for good. The owner of the run
/// starts the sketch again when a wake source fires.
void deepSleepNow(Machine m, SleepWake wake) {
  m.sync();
  m.hal.deepSleep(wake);
  m.startWait(DelayTask(1 << 62));
}

/// `ESP.restart()`: tells the HAL, then waits for good.
void restartNow(Machine m) {
  m.sync();
  m.hal.restart();
  m.startWait(DelayTask(1 << 62));
}

/// Light sleep: the sketch carries on from the call once a wake source
/// fires, checked every millisecond.
class _LightSleep extends WaitTask {
  _LightSleep(this.m, this.sources) : start = m.hal.micros {
    wakeAt = start;
  }

  final Machine m;
  final SleepWake sources;
  final int start;

  int? _cause() {
    final hal = m.hal;
    final t = sources.timerUs;
    if (t != null && hal.micros - start >= t) return WakeCause.timer;
    final p = sources.ext0Pin;
    if (p != null && hal.digitalRead(p) == sources.ext0Level) {
      return WakeCause.ext0;
    }
    if (sources.ext1Mask != 0) {
      final pins = [
        for (var b = 0; b < 64; b++)
          if (sources.ext1Mask >> b & 1 == 1) b,
      ];
      final high = pins.map(hal.digitalRead);
      final fire = sources.ext1AnyHigh
          ? high.any((h) => h)
          : high.every((h) => !h);
      if (fire) return WakeCause.ext1;
    }
    for (final e in sources.touchPins.entries) {
      if (_isTouch(m.board, hal.touchRead(e.key), e.value)) {
        return WakeCause.touchpad;
      }
    }
    return null;
  }

  @override
  bool wake(Machine m) {
    final cause = _cause();
    if (cause != null) {
      _sleep(m).lightCause = cause;
      result = 0;
      return true;
    }
    if (sources.never) {
      wakeAt = 1 << 62;
      return false;
    }
    final t = sources.timerUs;
    final next = m.hal.micros + 1000;
    wakeAt = t != null && start + t < next ? start + t : next;
    return false;
  }
}

NativeFn _ok() => _f((c) => Bound(c.t.int_, (_) => 0));

final Map<String, NativeFn> _sleepFunctions = {
  'esp_sleep_enable_timer_wakeup': _f((c) {
    c.need(1);
    final us = c.arg(0, c.t.ullong);
    final m = c.m;
    return Bound(c.t.int_, (s) {
      _sleep(m).timerUs = us(s) as int;
      return 0;
    });
  }),
  'esp_sleep_enable_ext0_wakeup': _f((c) {
    c.need(2);
    if (c.board.id == 'esp32c3') {
      c.error(
        'The ESP32-C3 has no ext0 wake. Use esp_deep_sleep_enable_gpio_wakeup.',
      );
    }
    final pin = c.int_(0), level = c.int_(1);
    final m = c.m;
    return Bound(c.t.int_, (s) {
      _sleep(m)
        ..ext0Pin = pin(s) as int
        ..ext0Level = level(s) != 0;
      return 0;
    });
  }),
  'esp_sleep_enable_ext1_wakeup': _ext1(),
  'esp_sleep_enable_ext1_wakeup_io': _ext1(),
  'esp_deep_sleep_enable_gpio_wakeup': _ext1(),
  'esp_sleep_enable_touchpad_wakeup': _f((c) {
    c.need(0);
    final m = c.m;
    return Bound(c.t.int_, (_) {
      _sleep(m).touch = true;
      return 0;
    });
  }),
  'esp_sleep_disable_wakeup_source': _f((c) {
    c.need(1);
    final src = c.int_(0);
    final m = c.m;
    return Bound(c.t.int_, (s) {
      final st = _sleep(m);
      switch (src(s) as int) {
        case WakeCause.timer:
          st.timerUs = null;
        case WakeCause.ext0:
          st.ext0Pin = null;
        case WakeCause.ext1:
          st.ext1Mask = 0;
        case WakeCause.touchpad:
          st.touch = false;
        case 1:
          m.libraryState.remove(_Sleep);
      }
      return 0;
    });
  }),
  'esp_deep_sleep_start': _f(waits: true, (c) {
    c.need(0);
    final m = c.m;
    return voidCall(c, (_) => deepSleepNow(m, _wakeOf(m)));
  }),
  'esp_deep_sleep': _f(waits: true, (c) {
    c.need(1);
    final us = c.arg(0, c.t.ullong);
    final m = c.m;
    return voidCall(c, (s) {
      _sleep(m).timerUs = us(s) as int;
      deepSleepNow(m, _wakeOf(m));
    });
  }),
  'esp_light_sleep_start': _f(waits: true, (c) {
    c.need(0);
    final m = c.m;
    return Bound(c.t.int_, (_) {
      m.sync();
      m.startWait(_LightSleep(m, _wakeOf(m)));
      return null;
    });
  }),
  'esp_sleep_get_wakeup_cause': _f((c) {
    c.need(0);
    final m = c.m;
    return Bound(c.t.int_, (_) => _sleep(m).lightCause ?? m.hal.wakeCause);
  }),
  'esp_sleep_get_ext1_wakeup_status': _f((c) {
    c.need(0);
    final m = c.m;
    return Bound(c.t.ullong, (_) {
      final mask = _sleep(m).ext1Mask;
      var out = 0;
      for (var b = 0; b < 64; b++) {
        if (mask >> b & 1 == 1 && m.hal.digitalRead(b)) out |= 1 << b;
      }
      return out;
    });
  }),
  'esp_reset_reason': _f((c) {
    c.need(0);
    final m = c.m;
    // ESP_RST_DEEPSLEEP after a deep sleep, else ESP_RST_POWERON.
    return Bound(
      c.t.int_,
      (_) => m.hal.wakeCause == WakeCause.undefined ? 1 : 8,
    );
  }),
  'esp_sleep_pd_config': _ok(),
  'gpio_hold_en': _ok(),
  'gpio_hold_dis': _ok(),
  'gpio_deep_sleep_hold_en': _f((c) => voidCall(c, (_) {})),
  'gpio_deep_sleep_hold_dis': _f((c) => voidCall(c, (_) {})),
  'rtc_gpio_pullup_en': _ok(),
  'rtc_gpio_pullup_dis': _ok(),
  'rtc_gpio_pulldown_en': _ok(),
  'rtc_gpio_pulldown_dis': _ok(),
  'rtc_gpio_isolate': _ok(),
  'esp_random': _f((c) {
    c.need(0);
    final m = c.m;
    return Bound(c.t.ulong, (_) {
      final st =
          m.libraryState.putIfAbsent(#espRandom, () => [0x9E3779B9]) as List;
      var x = st[0] as int;
      x ^= (x << 13) & 0xFFFFFFFF;
      x ^= x >> 17;
      x ^= (x << 5) & 0xFFFFFFFF;
      st[0] = x & 0xFFFFFFFF;
      return st[0];
    });
  }),
};

NativeFn _ext1() => _f((c) {
  c.need(2);
  final mask = c.arg(0, c.t.ullong);
  final mode = c.int_(1);
  final m = c.m;
  return Bound(c.t.int_, (s) {
    _sleep(m)
      ..ext1Mask = mask(s) as int
      ..ext1AnyHigh = mode(s) != 0;
    return 0;
  });
});

// ------------------------------------------------------------ ESP object

int _macWord(Machine m) {
  final parts = m.hal.network.macAddress
      .split(':')
      .map((p) => int.tryParse(p, radix: 16) ?? 0)
      .toList();
  var out = 0;
  for (var k = 0; k < parts.length && k < 6; k++) {
    out |= parts[k] << (8 * k);
  }
  return out;
}

NativeFn _const(CType Function(Types t) ty, Object value) =>
    NativeFn((c) => Bound(ty(c.t), (_) => value));

/// The `ESP` object of the ESP32 family or the ESP8266 on [b].
NativeClass espClassFor(Board b) {
  final esp32 = b.isEsp32Family;
  return NativeClass(
    'EspClass',
    construct: (c) => c.error('Use the ESP object.'),
    methods: {
      'restart': NativeFn(waits: true, (c) {
        c.need(0);
        final m = c.m;
        return voidCall(c, (_) => restartNow(m));
      }),
      if (!esp32)
        'reset': NativeFn(waits: true, (c) {
          c.need(0);
          final m = c.m;
          return voidCall(c, (_) => restartNow(m));
        }),
      'deepSleep': NativeFn(waits: true, (c) {
        if (c.n < 1 || c.n > 2) c.need(1);
        final us = c.arg(0, c.t.ullong);
        final m = c.m;
        return voidCall(c, (s) {
          final t = us(s) as int;
          deepSleepNow(m, SleepWake(timerUs: t == 0 && !esp32 ? null : t));
        });
      }),
      'getCpuFreqMHz': _const((t) => t.ulong, b.cpuMhz),
      'getFreeHeap': _const((t) => t.ulong, esp32 ? 294912 : 51200),
      'getFlashChipSize': _const((t) => t.ulong, 4194304),
      'getSketchSize': _const((t) => t.ulong, 286720),
      'getFreeSketchSpace': _const((t) => t.ulong, 1024000),
      'getCycleCount': NativeFn((c) {
        final m = c.m;
        return Bound(c.t.ulong, (_) => (m.now * m.board.cpuMhz) & 0xFFFFFFFF);
      }),
      if (esp32) ...{
        'getChipModel': NativeFn((c) => Bound(c.t.string, (_) => b.chipModel)),
        'getChipRevision': _const((t) => t.uchar, 3),
        'getChipCores': _const((t) => t.uchar, b.id == 'esp32c3' ? 1 : 2),
        'getHeapSize': _const((t) => t.ulong, 327680),
        'getMinFreeHeap': _const((t) => t.ulong, 270336),
        'getMaxAllocHeap': _const((t) => t.ulong, 110592),
        'getPsramSize': _const((t) => t.ulong, 0),
        'getFreePsram': _const((t) => t.ulong, 0),
        'getFlashChipSpeed': _const((t) => t.ulong, 80000000),
        'getSdkVersion': NativeFn((c) => Bound(c.t.string, (_) => 'v5.5')),
        'getEfuseMac': NativeFn((c) {
          final m = c.m;
          return Bound(c.t.ullong, (_) => _macWord(m));
        }),
      } else ...{
        'getChipId': NativeFn((c) {
          final m = c.m;
          return Bound(c.t.ulong, (_) => (_macWord(m) >> 24) & 0xFFFFFF);
        }),
        'getResetReason': NativeFn((c) {
          final m = c.m;
          return Bound(
            c.t.string,
            (_) => m.hal.wakeCause == WakeCause.timer
                ? 'Deep-Sleep Wake'
                : 'Power On',
          );
        }),
        'deepSleepMax': _const((t) => t.ullong, 12000000000),
      },
    },
  );
}

/// The ESP32 family's macros: the attributes, the GPIO numbers, the ADC,
/// touch and sleep constants, and FreeRTOS's.
Map<String, String> esp32Macros(Board b) => {
  'RTC_DATA_ATTR': '__omni_rtc',
  'RTC_NOINIT_ATTR': '__omni_rtc',
  'RTC_FAST_ATTR': '__omni_rtc',
  'RTC_SLOW_ATTR': '__omni_rtc',
  'IRAM_ATTR': '',
  'ARDUINO_ISR_ATTR': '',
  'DRAM_ATTR': '',
  'ESP_OK': '0',
  'ESP_FAIL': '(-1)',
  for (var n = 0; n <= 48; n++) 'GPIO_NUM_$n': '$n',
  'GPIO_NUM_NC': '(-1)',
  'ADC_0db': '0',
  'ADC_2_5db': '1',
  'ADC_6db': '2',
  'ADC_11db': '3',
  'ADC_ATTEN_DB_0': '0',
  'ADC_ATTEN_DB_2_5': '1',
  'ADC_ATTEN_DB_6': '2',
  'ADC_ATTEN_DB_11': '3',
  'ADC_ATTEN_DB_12': '3',
  'ESP_SLEEP_WAKEUP_UNDEFINED': '0',
  'ESP_SLEEP_WAKEUP_ALL': '1',
  'ESP_SLEEP_WAKEUP_EXT0': '2',
  'ESP_SLEEP_WAKEUP_EXT1': '3',
  'ESP_SLEEP_WAKEUP_TIMER': '4',
  'ESP_SLEEP_WAKEUP_TOUCHPAD': '5',
  'ESP_SLEEP_WAKEUP_ULP': '6',
  'ESP_SLEEP_WAKEUP_GPIO': '7',
  'ESP_SLEEP_WAKEUP_UART': '8',
  'ESP_EXT1_WAKEUP_ALL_LOW': '0',
  'ESP_EXT1_WAKEUP_ANY_LOW': '0',
  'ESP_EXT1_WAKEUP_ANY_HIGH': '1',
  'ESP_GPIO_WAKEUP_GPIO_LOW': '0',
  'ESP_GPIO_WAKEUP_GPIO_HIGH': '1',
  'ESP_RST_UNKNOWN': '0',
  'ESP_RST_POWERON': '1',
  'ESP_RST_SW': '3',
  'ESP_RST_PANIC': '4',
  'ESP_RST_DEEPSLEEP': '8',
  'NOTE_C': '0',
  'NOTE_Cs': '1',
  'NOTE_D': '2',
  'NOTE_Eb': '3',
  'NOTE_E': '4',
  'NOTE_F': '5',
  'NOTE_Fs': '6',
  'NOTE_G': '7',
  'NOTE_Gs': '8',
  'NOTE_A': '9',
  'NOTE_Bb': '10',
  'NOTE_B': '11',
  'NOTE_MAX': '12',
  'SOC_GPIO_PIN_COUNT': b.id == 'esp32c3'
      ? '22'
      : (b.id == 'esp32s3' ? '49' : '40'),
  'LEDC_TIMER_8_BIT': '8',
  'LEDC_TIMER_10_BIT': '10',
  'LEDC_TIMER_12_BIT': '12',
  'LEDC_TIMER_13_BIT': '13',
  'SOC_LEDC_CHANNEL_NUM': '${b.ledc.$1}',
  'LEDC_CHANNELS': '${b.ledc.$1}',
  'LEDC_MAX_BIT_WIDTH': '${b.ledc.$2}',
};

/// The ESP8266 core's attributes.
const esp8266Macros = {
  'IRAM_ATTR': '',
  'ICACHE_RAM_ATTR': '',
  'ARDUINO_ISR_ATTR': '',
  'RF_DEFAULT': '0',
  'RF_CAL': '1',
  'RF_NO_CAL': '2',
  'RF_DISABLED': '4',
  'WAKE_RF_DEFAULT': '0',
  'WAKE_RFCAL': '1',
  'WAKE_NO_RFCAL': '2',
  'WAKE_RF_DISABLED': '4',
};

/// The ESP32 functions [b] has: touch only on the ESP32 and the S3, the
/// DAC only on the ESP32.
Map<String, NativeFn> esp32Functions(Board b) {
  return {
    ..._ledcFunctions,
    ..._adcFunctions,
    ..._sleepFunctions,
    if (b.dacPins.isNotEmpty) ..._dacFunctions,
    if (b.touchPins.isNotEmpty) ..._touchFunctions,
    if (b.id == 'esp32')
      'analogSetWidth': _f((c) {
        c.need(1);
        final bits = c.u8(0);
        final m = c.m;
        return voidCall(c, (s) => setAdcBits(m, bits(s) as int));
      }),
  };
}

/// Set by the core library, so analogSetWidth can change the resolution
/// analogRead returns.
void Function(Machine m, int bits) setAdcBits = (_, _) {};

final Map<String, CType Function(Types t)> esp32Types = {
  'gpio_num_t': (t) => t.int_,
  'esp_err_t': (t) => t.int_,
  'esp_sleep_wakeup_cause_t': (t) => t.int_,
  'esp_reset_reason_t': (t) => t.int_,
  'adc_attenuation_t': (t) => t.int_,
  'touch_value_t': (t) => t.ulong,
  'note_t': (t) => t.int_,
  'esp_sleep_ext1_wakeup_mode_t': (t) => t.int_,
};
