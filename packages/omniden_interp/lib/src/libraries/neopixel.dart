import '../natives.dart';
import '../runtime.dart';
import 'neopixel_tables.dart';

/// The Adafruit NeoPixel library, byte for byte: brightness scales the
/// stored pixels, and show() sends them in the strip's colour order.
class NeoPixelModel {
  NeoPixelModel(this.m, int n, this.pin, int type) {
    _setType(type);
    resize(n);
  }

  final Machine m;
  int pin;
  int count = 0;
  late int rOff, gOff, bOff, wOff;
  List<int> pixels = const [];
  int brightness = 0;

  bool get isRgb => wOff == rOff;
  int get stride => isRgb ? 3 : 4;

  void _setType(int t) {
    wOff = (t >> 6) & 3;
    rOff = (t >> 4) & 3;
    gOff = (t >> 2) & 3;
    bOff = t & 3;
  }

  void resize(int n) {
    count = n & 0xFFFF;
    pixels = List.filled(count * stride, 0);
  }

  void set(int n, int r, int g, int b, int w) {
    if (n >= count || n < 0) return;
    if (brightness != 0) {
      r = (r * brightness) >> 8;
      g = (g * brightness) >> 8;
      b = (b * brightness) >> 8;
      w = (w * brightness) >> 8;
    }
    final p = n * stride;
    pixels[p + rOff] = r & 0xFF;
    pixels[p + gOff] = g & 0xFF;
    pixels[p + bOff] = b & 0xFF;
    if (!isRgb) pixels[p + wOff] = w & 0xFF;
  }

  void setColor(int n, int c) =>
      set(n, (c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF, (c >> 24) & 0xFF);

  int get(int n) {
    if (n >= count || n < 0) return 0;
    final p = n * stride;
    int ch(int off) => brightness != 0
        ? ((pixels[p + off] << 8) ~/ brightness) & 0xFFFFFFFF
        : pixels[p + off];
    final rgb = (ch(rOff) << 16) | (ch(gOff) << 8) | ch(bOff);
    return isRgb ? rgb & 0xFFFFFFFF : ((ch(wOff) << 24) | rgb) & 0xFFFFFFFF;
  }

  void setBrightness(int b) {
    final nb = (b + 1) & 0xFF;
    if (nb == brightness) return;
    final old = (brightness - 1) & 0xFF;
    int scale;
    if (old == 0) {
      scale = 0;
    } else if (b == 255) {
      scale = 65535 ~/ old;
    } else {
      scale = (((nb << 8) - 1) & 0xFFFF) ~/ old;
    }
    for (var i = 0; i < pixels.length; i++) {
      pixels[i] = ((pixels[i] * scale) >> 8) & 0xFF;
    }
    brightness = nb;
  }

  void show() {
    m.sync();
    m.hal.ledStripWrite(pin, List.of(pixels));
    // 30 us per pixel at 800 kHz, plus the 300 us latch.
    m.advance(count * 30 + 300);
  }
}

int colorHsv(int hue, int sat, int val) {
  hue = ((hue * 1530 + 32768) ~/ 65536) & 0xFFFF;
  int r, g, b;
  if (hue < 510) {
    b = 0;
    if (hue < 255) {
      r = 255;
      g = hue;
    } else {
      r = 510 - hue;
      g = 255;
    }
  } else if (hue < 1020) {
    r = 0;
    if (hue < 765) {
      g = 255;
      b = hue - 510;
    } else {
      g = 1020 - hue;
      b = 255;
    }
  } else if (hue < 1530) {
    g = 0;
    if (hue < 1275) {
      r = hue - 1020;
      b = 255;
    } else {
      r = 255;
      b = 1530 - hue;
    }
  } else {
    r = 255;
    g = 0;
    b = 0;
  }
  final v1 = 1 + val;
  final s1 = 1 + sat;
  final s2 = 255 - sat;
  return (((((((r * s1) >> 8) + s2) * v1) & 0xff00) << 8) |
          (((((g * s1) >> 8) + s2) * v1) & 0xff00) |
          (((((b * s1) >> 8) + s2) * v1) >> 8)) &
      0xFFFFFFFF;
}

int gamma32(int x) {
  var out = 0;
  for (var k = 0; k < 4; k++) {
    out |= neoPixelGamma[(x >> (8 * k)) & 0xFF] << (8 * k);
  }
  return out & 0xFFFFFFFF;
}

NeoPixelModel _np(Object? o) => o as NeoPixelModel;

Bound _color(CallCtx c) {
  c.need(3, 4);
  final r = c.u8(0), g = c.u8(1), b = c.u8(2);
  final w = c.n > 3 ? c.u8(3) : (_) => 0;
  return Bound(
    c.t.ulong,
    (s) =>
        (((w(s) as int) << 24) |
            ((r(s) as int) << 16) |
            ((g(s) as int) << 8) |
            (b(s) as int)) &
        0xFFFFFFFF,
  );
}

Bound _hsv(CallCtx c) {
  c.need(1, 3);
  final h = c.u16(0);
  final sat = c.n > 1 ? c.u8(1) : (_) => 255;
  final val = c.n > 2 ? c.u8(2) : (_) => 255;
  return Bound(
    c.t.ulong,
    (s) => colorHsv(h(s) as int, sat(s) as int, val(s) as int),
  );
}

Bound _gamma8(CallCtx c) {
  final v = c.u8(0);
  return Bound(c.t.uchar, (s) => neoPixelGamma[v(s) as int]);
}

Bound _gamma32(CallCtx c) {
  final v = c.ulong(0);
  return Bound(c.t.ulong, (s) => gamma32(v(s) as int));
}

Bound _sine8(CallCtx c) {
  final v = c.u8(0);
  return Bound(c.t.uchar, (s) => neoPixelSine[v(s) as int]);
}

final neoPixelClass = NativeClass(
  'Adafruit_NeoPixel',
  construct: (c) {
    c.need(0, 3);
    final n = c.intOr(0, 0, c.t.ushort);
    final pin = c.intOr(1, 6, c.t.int_);
    final type = c.intOr(2, 0x52, c.t.uint);
    final m = c.m;
    return Bound(
      c.t.void_,
      (s) => NeoPixelModel(m, n(s) as int, pin(s) as int, type(s) as int),
    );
  },
  methods: {
    'begin': NativeFn((c) => voidCall(c, (_) {})),
    'show': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _np(self(s)).show());
    }),
    'setPin': NativeFn((c) {
      final self = c.selfEv;
      final p = c.int_(0);
      return voidCall(c, (s) => _np(self(s)).pin = p(s) as int);
    }),
    'updateLength': NativeFn((c) {
      final self = c.selfEv;
      final n = c.u16(0);
      return voidCall(c, (s) => _np(self(s)).resize(n(s) as int));
    }),
    'updateType': NativeFn((c) {
      final self = c.selfEv;
      final t = c.uint(0);
      return voidCall(c, (s) {
        final np = _np(self(s));
        np._setType(t(s) as int);
        np.resize(np.count);
      });
    }),
    'setPixelColor': NativeFn((c) {
      c.need(2, 5);
      final self = c.selfEv;
      final n = c.u16(0);
      if (c.n == 2) {
        final col = c.ulong(1);
        return voidCall(
          c,
          (s) => _np(self(s)).setColor(n(s) as int, col(s) as int),
        );
      }
      if (c.n < 4) {
        c.error('setPixelColor takes a colour, or red, green and blue.');
      }
      final r = c.u8(1), g = c.u8(2), b = c.u8(3);
      final w = c.n > 4 ? c.u8(4) : (_) => 0;
      return voidCall(
        c,
        (s) => _np(
          self(s),
        ).set(n(s) as int, r(s) as int, g(s) as int, b(s) as int, w(s) as int),
      );
    }),
    'getPixelColor': NativeFn((c) {
      final self = c.selfEv;
      final n = c.u16(0);
      return Bound(c.t.ulong, (s) => _np(self(s)).get(n(s) as int));
    }),
    'fill': NativeFn((c) {
      c.need(0, 3);
      final self = c.selfEv;
      final col = c.intOr(0, 0, c.t.ulong);
      final first = c.intOr(1, 0, c.t.ushort);
      final cnt = c.intOr(2, 0, c.t.ushort);
      return voidCall(c, (s) {
        final np = _np(self(s));
        final f = first(s) as int;
        if (f >= np.count) return;
        var end = (cnt(s) as int) == 0 ? np.count : f + (cnt(s) as int);
        if (end > np.count) end = np.count;
        for (var i = f; i < end; i++) {
          np.setColor(i, col(s) as int);
        }
      });
    }),
    'clear': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(
        c,
        (s) => _np(self(s)).pixels.fillRange(0, _np(self(s)).pixels.length, 0),
      );
    }),
    'setBrightness': NativeFn((c) {
      final self = c.selfEv;
      final b = c.u8(0);
      return voidCall(c, (s) => _np(self(s)).setBrightness(b(s) as int));
    }),
    'getBrightness': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.uchar, (s) => (_np(self(s)).brightness - 1) & 0xFF);
    }),
    'numPixels': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.ushort, (s) => _np(self(s)).count);
    }),
    'canShow': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'Color': NativeFn(_color),
    'ColorHSV': NativeFn(_hsv),
    'gamma8': NativeFn(_gamma8),
    'gamma32': NativeFn(_gamma32),
    'sine8': NativeFn(_sine8),
  },
  statics: {
    'Color': NativeFn(_color),
    'ColorHSV': NativeFn(_hsv),
    'gamma8': NativeFn(_gamma8),
    'gamma32': NativeFn(_gamma32),
    'sine8': NativeFn(_sine8),
  },
);

final neoPixelLibrary = Library(
  name: 'Adafruit NeoPixel',
  headers: const ['Adafruit_NeoPixel.h'],
  macros: const {
    'NEO_RGB': '((0 << 6) | (0 << 4) | (1 << 2) | (2))',
    'NEO_RBG': '((0 << 6) | (0 << 4) | (2 << 2) | (1))',
    'NEO_GRB': '((1 << 6) | (1 << 4) | (0 << 2) | (2))',
    'NEO_GBR': '((2 << 6) | (2 << 4) | (0 << 2) | (1))',
    'NEO_BRG': '((1 << 6) | (1 << 4) | (2 << 2) | (0))',
    'NEO_BGR': '((2 << 6) | (2 << 4) | (1 << 2) | (0))',
    'NEO_WRGB': '((0 << 6) | (1 << 4) | (2 << 2) | (3))',
    'NEO_RGBW': '((3 << 6) | (0 << 4) | (1 << 2) | (2))',
    'NEO_GRBW': '((3 << 6) | (1 << 4) | (0 << 2) | (2))',
    'NEO_KHZ800': '0x0000',
    'NEO_KHZ400': '0x0100',
  },
  classes: [neoPixelClass],
);
