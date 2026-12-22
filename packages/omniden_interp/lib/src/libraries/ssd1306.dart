import '../core_lib.dart' show printMethods;
import '../errors.dart';
import '../natives.dart';
import 'wire.dart';
import '../runtime.dart';
import 'gfx_font.dart';

/// Adafruit_SSD1306 on Adafruit_GFX, over I2C: a buffer of one bit a pixel
/// in pages of eight rows, the graphics library's drawing and its classic
/// 5x7 font, and the same command and data bytes the real library sends,
/// so a simulated SSD1306 shows the same pixels. The start-up splash logo
/// is left out, as when the library is built with SSD1306_NO_SPLASH.

const _black = 0;
const _white = 1;
const _inverse = 2;

class Ssd1306Model {
  Ssd1306Model(this.m, this.rawWidth, this.rawHeight)
    : buffer = List.filled(rawWidth * ((rawHeight + 7) ~/ 8), 0),
      width = rawWidth,
      height = rawHeight;

  final Machine m;

  /// The panel's own size, WIDTH and HEIGHT in the library.
  final int rawWidth;
  final int rawHeight;
  final List<int> buffer;
  int address = 0x3C;
  int vcc = 0x02;
  int contrast = 0x8F;
  int rotation = 0;

  /// The size as rotated, _width and _height in the library.
  int width;
  int height;
  int cursorX = 0;
  int cursorY = 0;
  int sizeX = 1;
  int sizeY = 1;
  int color = 0xFFFF;
  int background = 0xFFFF;
  bool wrap = true;
  bool cp437 = false;

  /// What one Wire transmission holds: 32 bytes on AVR, 128 elsewhere.
  int get wireMax => m.board.isAvr || m.board.isRp2 ? 32 : 128;

  // --------------------------------------------------------------- pixels

  void pixel(int x, int y, int c) {
    if (x < 0 || x >= width || y < 0 || y >= height) return;
    switch (rotation) {
      case 1:
        final t = x;
        x = rawWidth - y - 1;
        y = t;
      case 2:
        x = rawWidth - x - 1;
        y = rawHeight - y - 1;
      case 3:
        final t = x;
        x = y;
        y = rawHeight - t - 1;
    }
    final i = x + (y ~/ 8) * rawWidth;
    final bit = 1 << (y & 7);
    switch (c) {
      case _white:
        buffer[i] |= bit;
      case _black:
        buffer[i] &= ~bit & 0xFF;
      case _inverse:
        buffer[i] ^= bit;
    }
  }

  bool pixelAt(int x, int y) {
    if (x < 0 || x >= width || y < 0 || y >= height) return false;
    switch (rotation) {
      case 1:
        final t = x;
        x = rawWidth - y - 1;
        y = t;
      case 2:
        x = rawWidth - x - 1;
        y = rawHeight - y - 1;
      case 3:
        final t = x;
        x = y;
        y = rawHeight - t - 1;
    }
    return buffer[x + (y ~/ 8) * rawWidth] & (1 << (y & 7)) != 0;
  }

  void hLine(int x, int y, int w, int c) {
    for (var i = 0; i < w; i++) {
      pixel(x + i, y, c);
    }
  }

  void vLine(int x, int y, int h, int c) {
    for (var i = 0; i < h; i++) {
      pixel(x, y + i, c);
    }
  }

  void fillRect(int x, int y, int w, int h, int c) {
    for (var i = x; i < x + w; i++) {
      vLine(i, y, h, c);
    }
  }

  void line(int x0, int y0, int x1, int y1, int c) {
    if (x0 == x1) {
      if (y0 > y1) (y0, y1) = (y1, y0);
      vLine(x0, y0, y1 - y0 + 1, c);
      return;
    }
    if (y0 == y1) {
      if (x0 > x1) (x0, x1) = (x1, x0);
      hLine(x0, y0, x1 - x0 + 1, c);
      return;
    }
    final steep = (y1 - y0).abs() > (x1 - x0).abs();
    if (steep) {
      (x0, y0) = (y0, x0);
      (x1, y1) = (y1, x1);
    }
    if (x0 > x1) {
      (x0, x1) = (x1, x0);
      (y0, y1) = (y1, y0);
    }
    final dx = x1 - x0, dy = (y1 - y0).abs();
    var err = dx ~/ 2;
    final step = y0 < y1 ? 1 : -1;
    for (; x0 <= x1; x0++) {
      steep ? pixel(y0, x0, c) : pixel(x0, y0, c);
      err -= dy;
      if (err < 0) {
        y0 += step;
        err += dx;
      }
    }
  }

  void rect(int x, int y, int w, int h, int c) {
    hLine(x, y, w, c);
    hLine(x, y + h - 1, w, c);
    vLine(x, y, h, c);
    vLine(x + w - 1, y, h, c);
  }

  void circle(int x0, int y0, int r, int c) {
    var f = 1 - r, ddx = 1, ddy = -2 * r, x = 0, y = r;
    pixel(x0, y0 + r, c);
    pixel(x0, y0 - r, c);
    pixel(x0 + r, y0, c);
    pixel(x0 - r, y0, c);
    while (x < y) {
      if (f >= 0) {
        y--;
        ddy += 2;
        f += ddy;
      }
      x++;
      ddx += 2;
      f += ddx;
      pixel(x0 + x, y0 + y, c);
      pixel(x0 - x, y0 + y, c);
      pixel(x0 + x, y0 - y, c);
      pixel(x0 - x, y0 - y, c);
      pixel(x0 + y, y0 + x, c);
      pixel(x0 - y, y0 + x, c);
      pixel(x0 + y, y0 - x, c);
      pixel(x0 - y, y0 - x, c);
    }
  }

  void circleHelper(int x0, int y0, int r, int corners, int c) {
    var f = 1 - r, ddx = 1, ddy = -2 * r, x = 0, y = r;
    while (x < y) {
      if (f >= 0) {
        y--;
        ddy += 2;
        f += ddy;
      }
      x++;
      ddx += 2;
      f += ddx;
      if (corners & 0x4 != 0) {
        pixel(x0 + x, y0 + y, c);
        pixel(x0 + y, y0 + x, c);
      }
      if (corners & 0x2 != 0) {
        pixel(x0 + x, y0 - y, c);
        pixel(x0 + y, y0 - x, c);
      }
      if (corners & 0x8 != 0) {
        pixel(x0 - y, y0 + x, c);
        pixel(x0 - x, y0 + y, c);
      }
      if (corners & 0x1 != 0) {
        pixel(x0 - y, y0 - x, c);
        pixel(x0 - x, y0 - y, c);
      }
    }
  }

  void fillCircleHelper(int x0, int y0, int r, int corners, int delta, int c) {
    var f = 1 - r, ddx = 1, ddy = -2 * r, x = 0, y = r, px = x, py = y;
    delta++;
    while (x < y) {
      if (f >= 0) {
        y--;
        ddy += 2;
        f += ddy;
      }
      x++;
      ddx += 2;
      f += ddx;
      if (x < y + 1) {
        if (corners & 1 != 0) vLine(x0 + x, y0 - y, 2 * y + delta, c);
        if (corners & 2 != 0) vLine(x0 - x, y0 - y, 2 * y + delta, c);
      }
      if (y != py) {
        if (corners & 1 != 0) vLine(x0 + py, y0 - px, 2 * px + delta, c);
        if (corners & 2 != 0) vLine(x0 - py, y0 - px, 2 * px + delta, c);
        py = y;
      }
      px = x;
    }
  }

  void fillCircle(int x0, int y0, int r, int c) {
    vLine(x0, y0 - r, 2 * r + 1, c);
    fillCircleHelper(x0, y0, r, 3, 0, c);
  }

  void roundRect(int x, int y, int w, int h, int r, int c) {
    final max = (w < h ? w : h) ~/ 2;
    if (r > max) r = max;
    hLine(x + r, y, w - 2 * r, c);
    hLine(x + r, y + h - 1, w - 2 * r, c);
    vLine(x, y + r, h - 2 * r, c);
    vLine(x + w - 1, y + r, h - 2 * r, c);
    circleHelper(x + r, y + r, r, 1, c);
    circleHelper(x + w - r - 1, y + r, r, 2, c);
    circleHelper(x + w - r - 1, y + h - r - 1, r, 4, c);
    circleHelper(x + r, y + h - r - 1, r, 8, c);
  }

  void fillRoundRect(int x, int y, int w, int h, int r, int c) {
    final max = (w < h ? w : h) ~/ 2;
    if (r > max) r = max;
    fillRect(x + r, y, w - 2 * r, h, c);
    fillCircleHelper(x + w - r - 1, y + r, r, 1, h - 2 * r - 1, c);
    fillCircleHelper(x + r, y + r, r, 2, h - 2 * r - 1, c);
  }

  void triangle(int x0, int y0, int x1, int y1, int x2, int y2, int c) {
    line(x0, y0, x1, y1, c);
    line(x1, y1, x2, y2, c);
    line(x2, y2, x0, y0, c);
  }

  void fillTriangle(int x0, int y0, int x1, int y1, int x2, int y2, int c) {
    if (y0 > y1) {
      (y0, y1) = (y1, y0);
      (x0, x1) = (x1, x0);
    }
    if (y1 > y2) {
      (y2, y1) = (y1, y2);
      (x2, x1) = (x1, x2);
    }
    if (y0 > y1) {
      (y0, y1) = (y1, y0);
      (x0, x1) = (x1, x0);
    }
    if (y0 == y2) {
      var a = x0, b = x0;
      if (x1 < a) {
        a = x1;
      } else if (x1 > b) {
        b = x1;
      }
      if (x2 < a) {
        a = x2;
      } else if (x2 > b) {
        b = x2;
      }
      hLine(a, y0, b - a + 1, c);
      return;
    }
    final dx01 = x1 - x0, dy01 = y1 - y0, dx02 = x2 - x0, dy02 = y2 - y0;
    final dx12 = x2 - x1, dy12 = y2 - y1;
    var sa = 0, sb = 0;
    final last = y1 == y2 ? y1 : y1 - 1;
    var y = y0;
    for (; y <= last; y++) {
      var a = x0 + sa ~/ dy01, b = x0 + sb ~/ dy02;
      sa += dx01;
      sb += dx02;
      if (a > b) (a, b) = (b, a);
      hLine(a, y, b - a + 1, c);
    }
    sa = dx12 * (y - y1);
    sb = dx02 * (y - y0);
    for (; y <= y2; y++) {
      var a = x1 + sa ~/ dy12, b = x0 + sb ~/ dy02;
      sa += dx12;
      sb += dx02;
      if (a > b) (a, b) = (b, a);
      hLine(a, y, b - a + 1, c);
    }
  }

  void bitmap(int x, int y, List<int> bits, int w, int h, int c, int? bg) {
    final byteWidth = (w + 7) ~/ 8;
    var b = 0;
    for (var j = 0; j < h; j++, y++) {
      for (var i = 0; i < w; i++) {
        if (i & 7 != 0) {
          b = (b << 1) & 0xFF;
        } else {
          b = bits[j * byteWidth + i ~/ 8] & 0xFF;
        }
        if (b & 0x80 != 0) {
          pixel(x + i, y, c);
        } else if (bg != null) {
          pixel(x + i, y, bg);
        }
      }
    }
  }

  // ----------------------------------------------------------------- text

  void char(int x, int y, int ch, int c, int bg, int sx, int sy) {
    ch &= 0xFF;
    if (x >= width || y >= height || x + 6 * sx - 1 < 0 || y + 8 * sy - 1 < 0) {
      return;
    }
    if (!cp437 && ch >= 176) ch++;
    for (var i = 0; i < 5; i++) {
      var line = gfxFont5x7[(ch * 5 + i) % gfxFont5x7.length];
      for (var j = 0; j < 8; j++, line >>= 1) {
        if (line & 1 != 0) {
          sx == 1 && sy == 1
              ? pixel(x + i, y + j, c)
              : fillRect(x + i * sx, y + j * sy, sx, sy, c);
        } else if (bg != c) {
          sx == 1 && sy == 1
              ? pixel(x + i, y + j, bg)
              : fillRect(x + i * sx, y + j * sy, sx, sy, bg);
        }
      }
    }
    if (bg != c) {
      sx == 1 && sy == 1
          ? vLine(x + 5, y, 8, bg)
          : fillRect(x + 5 * sx, y, sx, 8 * sy, bg);
    }
  }

  void write(int ch) {
    if (ch == 0x0A) {
      cursorX = 0;
      cursorY += sizeY * 8;
    } else if (ch != 0x0D) {
      if (wrap && cursorX + sizeX * 6 > width) {
        cursorX = 0;
        cursorY += sizeY * 8;
      }
      char(cursorX, cursorY, ch, color, background, sizeX, sizeY);
      cursorX += sizeX * 6;
    }
  }

  void setRotation(int r) {
    rotation = r & 3;
    width = rotation.isEven ? rawWidth : rawHeight;
    height = rotation.isEven ? rawHeight : rawWidth;
  }

  // ---------------------------------------------------------------- bytes

  void _send(List<int> bytes) {
    m.sync();
    m.hal.i2cWrite(address, bytes);
  }

  void command1(int c) => _send([0x00, c & 0xFF]);

  void commandList(List<int> list) {
    var out = <int>[0x00];
    for (final c in list) {
      if (out.length >= wireMax) {
        _send(out);
        out = [0x00];
      }
      out.add(c & 0xFF);
    }
    _send(out);
  }

  bool begin(int vcs, int addr) {
    buffer.fillRange(0, buffer.length, 0);
    vcc = vcs;
    address = addr != 0 ? addr : (rawHeight == 32 ? 0x3C : 0x3D);
    commandList(const [0xAE, 0xD5, 0x80, 0xA8]);
    command1(rawHeight - 1);
    commandList(const [0xD3, 0x00, 0x40, 0x8D]);
    command1(vcc == 0x01 ? 0x10 : 0x14);
    commandList(const [0x20, 0x00, 0xA1, 0xC8]);
    var comPins = 0x02;
    contrast = 0x8F;
    if (rawWidth == 128 && rawHeight == 64) {
      comPins = 0x12;
      contrast = vcc == 0x01 ? 0x9F : 0xCF;
    } else if (rawWidth == 96 && rawHeight == 16) {
      contrast = vcc == 0x01 ? 0x10 : 0xAF;
    } else if (rawWidth == 64 && rawHeight == 32) {
      comPins = 0x12;
      contrast = vcc == 0x01 ? 0x10 : 0xCF;
    }
    command1(0xDA);
    command1(comPins);
    command1(0x81);
    command1(contrast);
    command1(0xD9);
    command1(vcc == 0x01 ? 0x22 : 0xF1);
    commandList(const [0xDB, 0x40, 0xA4, 0xA6, 0x2E, 0xAF]);
    return true;
  }

  void display() {
    commandList(const [0x22, 0, 0xFF, 0x21]);
    if (rawWidth == 64) {
      command1(0x20);
      command1(0x20 + rawWidth - 1);
    } else {
      command1(0);
      command1(rawWidth - 1);
    }
    var out = <int>[0x40];
    for (final b in buffer) {
      if (out.length >= wireMax) {
        _send(out);
        out = [0x40];
      }
      out.add(b);
    }
    _send(out);
  }
}

Ssd1306Model _d(Object? o) => o as Ssd1306Model;

/// A method taking [n] whole-number arguments.
NativeFn _ints(
  int n,
  void Function(Ssd1306Model d, List<int> a) body, {
  int? max,
}) => NativeFn((c) {
  c.need(n, max ?? n);
  final self = c.selfEv;
  final a = [for (var k = 0; k < c.n; k++) c.int_(k)];
  return voidCall(
    c,
    (s) => body(_d(self(s)), [for (final e in a) e(s) as int]),
  );
});

List<int> _bytes(Object? p, int n, SourceLoc loc) {
  if (p is! Ptr) throw RuntimeFault('The bitmap pointer is NULL.', loc);
  return [for (var k = 0; k < n; k++) (p.plus(k).read(loc) as int) & 0xFF];
}

NativeFn _getter(int Function(Ssd1306Model d) f) => NativeFn((c) {
  c.need(0);
  final self = c.selfEv;
  return Bound(c.t.short, (s) => f(_d(self(s))));
});

final ssd1306Class = NativeClass(
  'Adafruit_SSD1306',
  construct: (c) {
    c.need(0, 6);
    if (c.n > 2 && !c.isText(2)) {
      final t = c.type(2);
      if (t.name.contains('SPI')) {
        c.error(
          'The SSD1306 over SPI is not in the interpreter; wire it to I2C.',
        );
      }
    }
    final w = c.n >= 2 ? c.int_(0) : (_) => 128;
    final h = c.n >= 2 ? c.int_(1) : (_) => 64;
    final m = c.m;
    return Bound(c.t.void_, (s) => Ssd1306Model(m, w(s) as int, h(s) as int));
  },
  methods: {
    ...printMethods((self, text) {
      final d = self as Ssd1306Model;
      for (final ch in text.codeUnits) {
        d.write(ch & 0xFF);
      }
    }),
    'begin': NativeFn((c) {
      c.need(0, 4);
      final self = c.selfEv;
      final vcs = c.n > 0 ? c.u8(0) : (_) => 0x02;
      final addr = c.n > 1 ? c.u8(1) : (_) => 0;
      return Bound(
        c.t.bool_,
        (s) => _d(self(s)).begin(vcs(s) as int, addr(s) as int) ? 1 : 0,
      );
    }),
    'display': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _d(self(s)).display());
    }),
    'clearDisplay': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) {
        final d = _d(self(s));
        d.buffer.fillRange(0, d.buffer.length, 0);
      });
    }),
    'invertDisplay': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.boolean(0);
      return voidCall(c, (s) => _d(self(s)).command1(v(s) == 1 ? 0xA7 : 0xA6));
    }),
    'dim': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.boolean(0);
      return voidCall(c, (s) {
        final d = _d(self(s));
        d.command1(0x81);
        d.command1(v(s) == 1 ? 0 : d.contrast);
      });
    }),
    'ssd1306_command': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.u8(0);
      return voidCall(c, (s) => _d(self(s)).command1(v(s) as int));
    }),
    'startscrollright': _scroll(0x26),
    'startscrollleft': _scroll(0x27),
    'stopscroll': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _d(self(s)).command1(0x2E));
    }),
    'drawPixel': _ints(3, (d, a) => d.pixel(a[0], a[1], a[2])),
    'getPixel': NativeFn((c) {
      c.need(2);
      final self = c.selfEv;
      final x = c.int_(0), y = c.int_(1);
      return Bound(
        c.t.bool_,
        (s) => _d(self(s)).pixelAt(x(s) as int, y(s) as int) ? 1 : 0,
      );
    }),
    'drawFastHLine': _ints(4, (d, a) => d.hLine(a[0], a[1], a[2], a[3])),
    'drawFastVLine': _ints(4, (d, a) => d.vLine(a[0], a[1], a[2], a[3])),
    'drawLine': _ints(5, (d, a) => d.line(a[0], a[1], a[2], a[3], a[4])),
    'drawRect': _ints(5, (d, a) => d.rect(a[0], a[1], a[2], a[3], a[4])),
    'fillRect': _ints(5, (d, a) => d.fillRect(a[0], a[1], a[2], a[3], a[4])),
    'fillScreen': _ints(1, (d, a) => d.fillRect(0, 0, d.width, d.height, a[0])),
    'drawCircle': _ints(4, (d, a) => d.circle(a[0], a[1], a[2], a[3])),
    'fillCircle': _ints(4, (d, a) => d.fillCircle(a[0], a[1], a[2], a[3])),
    'drawRoundRect': _ints(
      6,
      (d, a) => d.roundRect(a[0], a[1], a[2], a[3], a[4], a[5]),
    ),
    'fillRoundRect': _ints(
      6,
      (d, a) => d.fillRoundRect(a[0], a[1], a[2], a[3], a[4], a[5]),
    ),
    'drawTriangle': _ints(
      7,
      (d, a) => d.triangle(a[0], a[1], a[2], a[3], a[4], a[5], a[6]),
    ),
    'fillTriangle': _ints(
      7,
      (d, a) => d.fillTriangle(a[0], a[1], a[2], a[3], a[4], a[5], a[6]),
    ),
    'drawChar': _ints(
      6,
      (d, a) => d.char(
        a[0],
        a[1],
        a[2],
        a[3],
        a[4],
        a[5],
        a.length > 6 ? a[6] : a[5],
      ),
      max: 7,
    ),
    'drawBitmap': NativeFn((c) {
      c.need(6, 7);
      final self = c.selfEv;
      final x = c.int_(0), y = c.int_(1);
      final bits = c.raw(2);
      final w = c.int_(3), h = c.int_(4), col = c.int_(5);
      final bg = c.n > 6 ? c.int_(6) : null;
      final loc = c.loc;
      return voidCall(c, (s) {
        final ww = w(s) as int, hh = h(s) as int;
        _d(self(s)).bitmap(
          x(s) as int,
          y(s) as int,
          _bytes(bits(s), (ww + 7) ~/ 8 * hh, loc),
          ww,
          hh,
          col(s) as int,
          bg?.call(s) as int?,
        );
      });
    }),
    'setCursor': _ints(2, (d, a) {
      d.cursorX = a[0];
      d.cursorY = a[1];
    }),
    'getCursorX': _getter((d) => d.cursorX),
    'getCursorY': _getter((d) => d.cursorY),
    'setTextSize': _ints(1, (d, a) {
      d.sizeX = a[0] > 0 ? a[0] & 0xFF : 1;
      d.sizeY = (a.length > 1 ? a[1] : a[0]) > 0
          ? (a.length > 1 ? a[1] : a[0]) & 0xFF
          : 1;
    }, max: 2),
    'setTextColor': _ints(1, (d, a) {
      d.color = a[0];
      d.background = a.length > 1 ? a[1] : a[0];
    }, max: 2),
    'setTextWrap': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.boolean(0);
      return voidCall(c, (s) => _d(self(s)).wrap = v(s) == 1);
    }),
    'cp437': NativeFn((c) {
      final self = c.selfEv;
      final v = c.n > 0 ? c.boolean(0) : (_) => 1;
      return voidCall(c, (s) => _d(self(s)).cp437 = v(s) == 1);
    }),
    'setRotation': _ints(1, (d, a) => d.setRotation(a[0])),
    'getRotation': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.uchar, (s) => _d(self(s)).rotation);
    }),
    'width': _getter((d) => d.width),
    'height': _getter((d) => d.height),
  },
);

NativeFn _scroll(int cmd) => _ints(2, (d, a) {
  d.commandList([cmd, 0x00]);
  d.command1(a[0]);
  d.command1(0x00);
  d.command1(a[1]);
  d.commandList(const [0x00, 0xFF, 0x2F]);
});

final ssd1306Library = Library(
  name: 'Adafruit SSD1306',
  headers: const ['Adafruit_SSD1306.h', 'Adafruit_GFX.h'],
  macros: const {
    'SSD1306_BLACK': '0',
    'SSD1306_WHITE': '1',
    'SSD1306_INVERSE': '2',
    'BLACK': '0',
    'WHITE': '1',
    'INVERSE': '2',
    'SSD1306_SWITCHCAPVCC': '0x02',
    'SSD1306_EXTERNALVCC': '0x01',
    'SSD1306_DISPLAYOFF': '0xAE',
    'SSD1306_DISPLAYON': '0xAF',
    'SSD1306_SETCONTRAST': '0x81',
    'SSD1306_INVERTDISPLAY': '0xA7',
    'SSD1306_NORMALDISPLAY': '0xA6',
    'SSD1306_LCDWIDTH': '128',
    'SSD1306_LCDHEIGHT': '64',
  },
  classes: [ssd1306Class],
  uses: [wireLibrary],
);
