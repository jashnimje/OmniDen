/// The HD44780 character LCD controller, from the Hitachi datasheet: its
/// instruction set, DDRAM and CGRAM, the address counter, display shift and
/// the 4-bit interface.
library;

import 'dart:typed_data';

class Hd44780 {
  Hd44780({this.columns = 16, this.rows = 2}) {
    powerOn();
  }

  final int columns;
  final int rows;

  /// 80 bytes: line one at DDRAM 0x00 to 0x27 here at 0 to 39, line two at
  /// 0x40 to 0x67 here at 40 to 79.
  final Uint8List ddram = Uint8List(80);

  /// Eight 5x8 custom characters, eight rows each, low five bits used.
  final Uint8List cgram = Uint8List(64);

  bool eightBit = true;
  bool twoLines = false;
  bool displayOn = false;
  bool cursorOn = false;
  bool blinkOn = false;
  bool increment = true;
  bool shiftOnWrite = false;

  /// The address counter.
  int address = 0;
  bool _inCgram = false;

  /// How far the display window has shifted left, in characters.
  int shift = 0;

  int? _highNibble;

  /// Instructions and data seen, for tests.
  int writes = 0;

  /// The state after power-on: the controller's own reset, 8-bit mode,
  /// display off, the DDRAM full of spaces.
  void powerOn() {
    ddram.fillRange(0, 80, 0x20);
    cgram.fillRange(0, 64, 0);
    eightBit = true;
    twoLines = false;
    displayOn = false;
    cursorOn = false;
    blinkOn = false;
    increment = true;
    shiftOnWrite = false;
    address = 0;
    _inCgram = false;
    shift = 0;
    _highNibble = null;
  }

  /// The falling edge of E with [rs] and the four data lines D7..D4 in
  /// [nibble], as a 4-bit wired module sees it.
  void strobe4({required bool rs, required int nibble}) {
    if (eightBit) {
      // Only D7..D4 are wired, so D3..D0 read as zero.
      _execute(rs, (nibble & 0xf) << 4);
      return;
    }
    final high = _highNibble;
    if (high == null) {
      _highNibble = nibble & 0xf;
      return;
    }
    _highNibble = null;
    _execute(rs, (high << 4) | (nibble & 0xf));
  }

  /// A full 8-bit write.
  void write8({required bool rs, required int byte}) =>
      _execute(rs, byte & 0xff);

  void _execute(bool rs, int v) {
    writes++;
    if (rs) {
      _writeData(v);
      return;
    }
    if (v & 0x80 != 0) {
      _inCgram = false;
      address = v & 0x7f;
    } else if (v & 0x40 != 0) {
      _inCgram = true;
      address = v & 0x3f;
    } else if (v & 0x20 != 0) {
      final wasEight = eightBit;
      eightBit = v & 0x10 != 0;
      twoLines = v & 0x08 != 0;
      if (wasEight && !eightBit) _highNibble = null;
    } else if (v & 0x10 != 0) {
      final display = v & 0x08 != 0;
      final right = v & 0x04 != 0;
      if (display) {
        shift += right ? -1 : 1;
      } else {
        _step(right);
      }
    } else if (v & 0x08 != 0) {
      displayOn = v & 0x04 != 0;
      cursorOn = v & 0x02 != 0;
      blinkOn = v & 0x01 != 0;
    } else if (v & 0x04 != 0) {
      increment = v & 0x02 != 0;
      shiftOnWrite = v & 0x01 != 0;
    } else if (v & 0x02 != 0) {
      _inCgram = false;
      address = 0;
      shift = 0;
    } else if (v & 0x01 != 0) {
      ddram.fillRange(0, 80, 0x20);
      _inCgram = false;
      address = 0;
      shift = 0;
      increment = true;
    }
  }

  void _writeData(int v) {
    if (_inCgram) {
      cgram[address & 0x3f] = v & 0x1f;
      address = (address + (increment ? 1 : -1)) & 0x3f;
      return;
    }
    ddram[_index(address)] = v;
    _step(increment);
    if (shiftOnWrite) shift += increment ? 1 : -1;
  }

  void _step(bool up) {
    if (_inCgram) {
      address = (address + (up ? 1 : -1)) & 0x3f;
      return;
    }
    if (!twoLines) {
      address = (address + (up ? 1 : -1)) % 80;
      return;
    }
    if (up) {
      address = switch (address) {
        0x27 => 0x40,
        0x67 => 0x00,
        _ => address + 1,
      };
    } else {
      address = switch (address) {
        0x40 => 0x27,
        0x00 => 0x67,
        _ => address - 1,
      };
    }
  }

  int _index(int addr) {
    if (!twoLines) return addr % 80;
    final line = addr >= 0x40 ? 1 : 0;
    final col = (addr & 0x3f) % 40;
    return line * 40 + col;
  }

  /// The character code shown at [row], [column].
  int codeAt(int row, int column) {
    if (!twoLines) {
      final pos = (row * columns + column + shift) % 80;
      return ddram[pos < 0 ? pos + 80 : pos];
    }
    final line = row % 2;
    final col = (row ~/ 2) * columns + column + shift;
    final c = col % 40;
    return ddram[line * 40 + (c < 0 ? c + 40 : c)];
  }

  /// The codes on screen, one list per row.
  List<List<int>> get codes => [
    for (var r = 0; r < rows; r++)
      [for (var c = 0; c < columns; c++) codeAt(r, c)],
  ];

  /// The screen as text. Custom characters 0 to 7 come out as U+E000 to
  /// U+E007, so the app can draw their pattern from [cgram]. A blank string
  /// per row while the display is off.
  List<String> get lines => [
    for (final row in codes)
      displayOn ? String.fromCharCodes(row.map(romChar)) : ' ' * columns,
  ];

  /// The cursor's row and column when it is on screen.
  (int, int)? get cursor {
    if (_inCgram) return null;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < columns; c++) {
        final line = twoLines ? r % 2 : 0;
        final col = twoLines ? ((r ~/ 2) * columns + c + shift) % 40 : 0;
        final addr = twoLines
            ? line * 0x40 + col
            : (r * columns + c + shift) % 80;
        if (addr == address) return (r, c);
      }
    }
    return null;
  }

  /// The pattern of custom character [n]: eight rows of five bits.
  List<int> pattern(int n) => cgram.sublist((n & 7) * 8, (n & 7) * 8 + 8);

  /// The character ROM (A00, the common one) as Unicode, for the codes it
  /// shares with ASCII and a few more.
  static int romChar(int code) {
    if (code < 16) return 0xe000 + (code & 7);
    if (code == 0x5c) return 0xa5;
    if (code == 0x7e) return 0x2192;
    if (code == 0x7f) return 0x2190;
    if (code == 0xdf) return 0xb0;
    if (code >= 0x20 && code < 0x7e) return code;
    return 0x25a1;
  }
}
