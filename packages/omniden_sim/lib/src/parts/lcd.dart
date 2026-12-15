/// A 16x2 (or 20x4) character LCD on a PCF8574 I2C backpack, the module
/// the LiquidCrystal_I2C library drives.
library;

import '../bus/i2c.dart';
import '../electrical/network.dart';
import 'hd44780.dart';
import 'part.dart';

/// The PCF8574 is an 8-bit port expander. On these backpacks P0 is RS, P1
/// RW, P2 E, P3 the backlight, and P4 to P7 the LCD's D4 to D7. The LCD
/// latches on the falling edge of E.
class LcdI2cModel extends PartModel implements I2cDevice {
  LcdI2cModel(super.spec, super.kind);

  late final Hd44780 lcd = Hd44780(
    columns: (prop('columns') as num).toInt(),
    rows: (prop('rows') as num).toInt(),
  );

  int _port = 0xff;
  bool _wasPowered = false;

  @override
  int get i2cAddress => (prop('address') as num).toInt();

  @override
  void addElements() {
    // The logic and the backlight: about 20 mA at 5 V.
    element(Resistor(id, net('vcc'), net('gnd'), 250));
    // The backpack's own 4.7 kOhm pull-ups on SDA and SCL.
    element(Resistor(id, net('sda'), net('vcc'), 4700));
    element(Resistor(id, net('scl'), net('vcc'), 4700));
  }

  @override
  void start() {
    _wasPowered = powered;
    for (final n in [net('vcc'), net('gnd')]) {
      n.group?.onSolved((_) => _checkPower());
    }
  }

  void _checkPower() {
    final p = powered;
    if (p == _wasPowered) return;
    _wasPowered = p;
    if (p) lcd.powerOn();
    changed();
  }

  bool get backlight => _port & 0x08 != 0;

  @override
  bool i2cStart(bool read) => powered;

  @override
  bool i2cWrite(int byte) {
    if (!powered) return false;
    final old = _port;
    _port = byte;
    final eFell = old & 0x04 != 0 && byte & 0x04 == 0;
    if (eFell && old & 0x02 == 0) {
      lcd.strobe4(rs: old & 0x01 != 0, nibble: old >> 4);
      changed();
    } else if ((old ^ byte) & 0x08 != 0) {
      changed();
    }
    return true;
  }

  @override
  int i2cRead(bool ack) => _port;

  @override
  void i2cStop() {}

  List<String> get lines => powered
      ? lcd.lines
      : [for (var i = 0; i < lcd.rows; i++) ' ' * lcd.columns];

  @override
  Map<String, Object?> get state => {
    'lines': lines,
    'codes': lcd.codes,
    'backlight': powered && backlight,
    'display_on': powered && lcd.displayOn,
    'cursor': switch (lcd.cursor) {
      (final r, final c) when lcd.cursorOn => [r, c],
      _ => null,
    },
    'blink': lcd.blinkOn,
    'custom_chars': [for (var i = 0; i < 8; i++) lcd.pattern(i)],
    'powered': powered,
  };
}
