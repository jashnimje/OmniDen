/// The SSD1306 OLED display on I2C, 128x64 or 128x32.
library;

import 'package:omniden_interp/omniden_interp.dart' show gfxFont5x7;

import '../bus/i2c.dart';
import '../electrical/network.dart';
import 'part.dart';

/// An SSD1306 OLED module. It keeps the controller's display RAM, 128
/// columns by 8 pages of 8 rows, and decodes the command and data stream
/// the display libraries send: a control byte (0x00 for commands, 0x40
/// for data, with bit 7 set for a single byte followed by another control
/// byte), then the bytes.
///
/// Data lands where the addressing mode puts it: horizontal (0x20 0x00)
/// and vertical (0x20 0x01) step through the column and page windows set
/// by 0x21 and 0x22, and page mode (0x20 0x02) through one page from the
/// column set by 0x00 to 0x1F. The panel shows the RAM turned as segment
/// remap (0xA0 and 0xA1) and COM scan direction (0xC0 and 0xC8) say, so
/// with the library's A1 and C8 it reads the right way up.
class Ssd1306Model extends PartModel implements I2cDevice {
  Ssd1306Model(super.spec, super.kind);

  /// The display RAM, page by page: byte `page * 128 + column`, row
  /// `page * 8 + bit`.
  final List<int> ram = List.filled(1024, 0);

  bool displayOn = false;
  bool inverted = false;
  bool allOn = false;
  bool chargePump = false;
  int contrast = 0x7f;
  int multiplex = 63;
  bool segmentRemap = false;
  bool comReversed = false;
  int addressing = 2;
  int colStart = 0, colEnd = 127, pageStart = 0, pageEnd = 7;
  int _col = 0, _page = 0;

  /// Bytes the controller has taken, for tests and the app.
  int dataBytes = 0;

  // The transaction's decoding state.
  bool _expectControl = true;
  bool _single = false;
  bool _data = false;
  final List<int> _command = [];

  int get width => 128;
  int get height => (prop('height') as num) <= 32 ? 32 : 64;

  @override
  int get i2cAddress => (prop('address') as num).toInt();

  @override
  void addElements() {
    // About 20 mA with half the pixels lit, on the module's regulator.
    element(Resistor(id, net('vcc'), net('gnd'), 250));
    // The module's 10 kOhm pull-ups on SDA and SCL, to its own 3.3 V.
    _pullSda = driver('sda');
    _pullScl = driver('scl');
  }

  late final Driver _pullSda, _pullScl;

  @override
  void start() {
    _pullSda.set(3.3, 10000, strong: false);
    _pullScl.set(3.3, 10000, strong: false);
  }

  @override
  bool i2cStart(bool read) {
    // A command's arguments may come in later transactions, as the
    // library's one-byte command calls send them, so only the control
    // byte starts again.
    _expectControl = true;
    return powered;
  }

  @override
  bool i2cWrite(int byte) {
    if (!powered) return false;
    if (_expectControl) {
      _single = byte & 0x80 != 0;
      _data = byte & 0x40 != 0;
      _expectControl = false;
      return true;
    }
    if (_data) {
      _writeData(byte);
    } else {
      _commandByte(byte);
    }
    if (_single) _expectControl = true;
    return true;
  }

  @override
  int i2cRead(bool ack) => displayOn ? 0x00 : 0x40;

  @override
  void i2cStop() {
    _expectControl = true;
  }

  void _writeData(int byte) {
    ram[_page * 128 + _col] = byte & 0xff;
    dataBytes++;
    switch (addressing) {
      case 0:
        if (++_col > colEnd) {
          _col = colStart;
          if (++_page > pageEnd) _page = pageStart;
        }
      case 1:
        if (++_page > pageEnd) {
          _page = pageStart;
          if (++_col > colEnd) _col = colStart;
        }
      default:
        if (++_col > 127) _col = 0;
    }
    changed();
  }

  /// How many argument bytes follow each command that takes any.
  static int _argCount(int op) => switch (op) {
    0x81 || 0x20 || 0xa8 || 0xd3 || 0xd5 || 0xd9 || 0xda || 0xdb => 1,
    0x8d => 1,
    0x21 || 0x22 || 0xa3 => 2,
    0x26 || 0x27 => 6,
    0x29 || 0x2a => 5,
    _ => 0,
  };

  void _commandByte(int byte) {
    _command.add(byte & 0xff);
    if (_command.length <= _argCount(_command.first)) return;
    final c = List.of(_command);
    _command.clear();
    _run(c);
  }

  void _run(List<int> c) {
    final op = c.first;
    switch (op) {
      case 0xae || 0xaf:
        displayOn = op == 0xaf;
      case 0xa6 || 0xa7:
        inverted = op == 0xa7;
      case 0xa4 || 0xa5:
        allOn = op == 0xa5;
      case 0x81:
        contrast = c[1];
      case 0x8d:
        chargePump = c[1] & 0x04 != 0;
      case 0xa8:
        multiplex = c[1] & 0x3f;
      case 0xa0 || 0xa1:
        segmentRemap = op == 0xa1;
      case 0xc0 || 0xc8:
        comReversed = op == 0xc8;
      case 0x20:
        addressing = c[1] & 3;
      case 0x21:
        colStart = c[1] & 0x7f;
        colEnd = c[2] & 0x7f;
        _col = colStart;
      case 0x22:
        pageStart = c[1] & 7;
        pageEnd = c[2] & 7;
        _page = pageStart;
      default:
        if (op >= 0xb0 && op <= 0xb7) {
          _page = op & 7;
        } else if (op <= 0x0f) {
          _col = (_col & 0xf0) | op;
        } else if (op >= 0x10 && op <= 0x1f) {
          _col = ((op & 0x0f) << 4) | (_col & 0x0f);
        }
    }
    changed();
  }

  /// Whether the pixel at ([x], [y]) on the panel is lit, as a person sees
  /// it: the RAM turned by the remap and scan direction, inverted, all on,
  /// and dark while the display is off or unpowered.
  bool pixel(int x, int y) {
    if (!powered || !displayOn || x < 0 || x >= width || y < 0) return false;
    if (y >= height) return false;
    if (allOn) return true;
    final rx = segmentRemap ? x : 127 - x;
    final ry = comReversed ? y : multiplex - y;
    if (ry < 0 || ry > 63) return inverted;
    final lit = (ram[(ry >> 3) * 128 + rx] >> (ry & 7)) & 1 == 1;
    return lit != inverted;
  }

  /// How many pixels are lit.
  int get litPixels {
    var n = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (pixel(x, y)) n++;
      }
    }
    return n;
  }

  /// The panel as rows of `#` and `.`, for tests and messages.
  List<String> get rows => [
    for (var y = 0; y < height; y++)
      String.fromCharCodes([
        for (var x = 0; x < width; x++) pixel(x, y) ? 0x23 : 0x2e,
      ]),
  ];

  /// Whether [text] is drawn anywhere on the panel in the graphics
  /// library's classic font, at text size [size] or, when null, at 1, 2 or
  /// 3: each character a 5x8 cell plus a column of gap, the way the library
  /// prints it, lit on dark or dark on lit.
  bool shows(String text, {int? size}) {
    if (text.isEmpty) return true;
    for (final s in size == null ? const [1, 2, 3] : [size]) {
      if (findText(text, size: s) != null) return true;
    }
    return false;
  }

  /// Where [text] at [size] starts on the panel, or null.
  (int, int)? findText(String text, {int size = 1}) {
    final w = text.length * 6 * size - size;
    final h = 8 * size;
    if (w > width || h > height) return null;
    final panel = [
      for (var y = 0; y < height; y++)
        [for (var x = 0; x < width; x++) pixel(x, y)],
    ];
    bool cell(int x, int y) {
      final ch = text.codeUnitAt(x ~/ (6 * size));
      final col = (x % (6 * size)) ~/ size;
      if (col == 5) return false;
      final c = ch >= 176 ? ch + 1 : ch;
      final bits = gfxFont5x7[(c & 0xff) * 5 + col];
      return (bits >> (y ~/ size)) & 1 == 1;
    }

    for (var oy = 0; oy + h <= height; oy++) {
      for (var ox = 0; ox + w <= width; ox++) {
        for (final lit in const [true, false]) {
          var ok = true;
          for (var y = 0; y < h && ok; y++) {
            for (var x = 0; x < w; x++) {
              if (panel[oy + y][ox + x] != (cell(x, y) == lit)) {
                ok = false;
                break;
              }
            }
          }
          if (ok) return (ox, oy);
        }
      }
    }
    return null;
  }

  /// The panel as a person sees it, in the RAM's layout: byte
  /// `page * 128 + x` holds rows `page * 8` to `page * 8 + 7` of column x,
  /// with the turn, the inversion and the power already applied.
  List<int> get panel {
    final out = List.filled(width * height ~/ 8, 0);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (pixel(x, y)) out[(y >> 3) * width + x] |= 1 << (y & 7);
      }
    }
    return out;
  }

  @override
  Map<String, Object?> get state => {
    'panel': panel,
    'width': width,
    'height': height,
    'on': powered && displayOn,
    'inverted': inverted,
    'contrast': contrast,
    'flip_x': !segmentRemap,
    'flip_y': !comReversed,
    'ram': List<int>.of(ram),
    'powered': powered,
  };
}
