import '../core_lib.dart';
import '../natives.dart';
import '../runtime.dart';

/// The LiquidCrystal_I2C library: the same I2C bytes to the PCF8574
/// backpack, so a simulated HD44780 decodes them exactly as a real one.
class LcdModel {
  LcdModel(this.m, this.address, this.cols, this.rows);
  final Machine m;
  final int address;
  final int cols;
  final int rows;
  int backlight = 0;
  int function = 0;
  int control = 0;
  int mode = 0;

  static const _en = 0x04;
  static const _rs = 0x01;

  void _expander(int data) {
    m.sync();
    m.hal.i2cWrite(address, [(data | backlight) & 0xFF]);
  }

  void _pulse(int data) {
    _expander(data | _en);
    m.advance(1);
    _expander(data & ~_en);
    m.advance(50);
  }

  void _write4(int v) {
    _expander(v);
    _pulse(v);
  }

  void send(int value, int mode) {
    _write4((value & 0xF0) | mode);
    _write4(((value << 4) & 0xF0) | mode);
  }

  void command(int v) => send(v, 0);
  void write(int v) => send(v, _rs);

  void begin() {
    function = 0x00;
    if (rows > 1) function |= 0x08;
    m.sync();
    m.advance(50000);
    _expander(backlight);
    m.advance(1000000);
    _write4(0x03 << 4);
    m.advance(4500);
    _write4(0x03 << 4);
    m.advance(4500);
    _write4(0x03 << 4);
    m.advance(150);
    _write4(0x02 << 4);
    command(0x20 | function);
    control = 0x04;
    command(0x08 | control);
    clear();
    mode = 0x02;
    command(0x04 | mode);
    home();
  }

  void clear() {
    command(0x01);
    m.advance(2000);
  }

  void home() {
    command(0x02);
    m.advance(2000);
  }

  void setCursor(int col, int row) {
    const offsets = [0x00, 0x40, 0x14, 0x54];
    if (row > rows) row = rows - 1;
    command(0x80 | ((col + offsets[row & 3]) & 0x7F));
  }

  void setControl(int bit, bool on) {
    control = on ? control | bit : control & ~bit;
    command(0x08 | control);
  }

  void setMode(int bit, bool on) {
    mode = on ? mode | bit : mode & ~bit;
    command(0x04 | mode);
  }

  void text(String s) {
    for (final ch in s.codeUnits) {
      write(ch & 0xFF);
    }
  }
}

LcdModel _lcd(Object? o) => o as LcdModel;

NativeFn _simple(void Function(LcdModel l) f) => NativeFn((c) {
  final self = c.selfEv;
  return voidCall(c, (s) => f(_lcd(self(s))));
});

final lcdClass = NativeClass(
  'LiquidCrystal_I2C',
  construct: (c) {
    c.need(3);
    final a = c.u8(0), cols = c.u8(1), rows = c.u8(2);
    final m = c.m;
    return Bound(
      c.t.void_,
      (s) => LcdModel(m, a(s) as int, cols(s) as int, rows(s) as int),
    );
  },
  methods: {
    ...printMethods((self, text) => _lcd(self).text(text)),
    'init': _simple((l) => l.begin()),
    'begin': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _lcd(self(s)).begin());
    }),
    'clear': _simple((l) => l.clear()),
    'home': _simple((l) => l.home()),
    'setCursor': NativeFn((c) {
      c.need(2);
      final self = c.selfEv;
      final col = c.u8(0), row = c.u8(1);
      return voidCall(
        c,
        (s) => _lcd(self(s)).setCursor(col(s) as int, row(s) as int),
      );
    }),
    'backlight': _simple((l) {
      l.backlight = 0x08;
      l._expander(0);
    }),
    'noBacklight': _simple((l) {
      l.backlight = 0;
      l._expander(0);
    }),
    'display': _simple((l) => l.setControl(0x04, true)),
    'noDisplay': _simple((l) => l.setControl(0x04, false)),
    'cursor': _simple((l) => l.setControl(0x02, true)),
    'noCursor': _simple((l) => l.setControl(0x02, false)),
    'blink': _simple((l) => l.setControl(0x01, true)),
    'noBlink': _simple((l) => l.setControl(0x01, false)),
    'scrollDisplayLeft': _simple((l) => l.command(0x10 | 0x08)),
    'scrollDisplayRight': _simple((l) => l.command(0x10 | 0x08 | 0x04)),
    'leftToRight': _simple((l) => l.setMode(0x02, true)),
    'rightToLeft': _simple((l) => l.setMode(0x02, false)),
    'autoscroll': _simple((l) => l.setMode(0x01, true)),
    'noAutoscroll': _simple((l) => l.setMode(0x01, false)),
    'printstr': NativeFn((c) {
      final self = c.selfEv;
      final t = c.text(0);
      return voidCall(c, (s) => _lcd(self(s)).text(t(s) as String));
    }),
    'createChar': NativeFn((c) {
      c.need(2);
      final self = c.selfEv;
      final loc = c.u8(0);
      final p = c.raw(1);
      return voidCall(c, (s) {
        final l = _lcd(self(s));
        final at = (loc(s) as int) & 7;
        l.command(0x40 | (at << 3));
        final ptr = p(s) as Ptr;
        for (var k = 0; k < 8; k++) {
          l.write((ptr.plus(k).read(null) as int) & 0xFF);
        }
      });
    }),
  },
);

final lcdI2cLibrary = Library(
  name: 'LiquidCrystal I2C',
  headers: const ['LiquidCrystal_I2C.h'],
  classes: [lcdClass],
);
