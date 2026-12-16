import 'board.dart';
import 'types.dart';

/// Number and text formatting the way the board cores do it, so that
/// `Serial.print` and `String(x)` give the same characters as a real
/// board.

/// `Print::printNumber`: an unsigned value in [base], upper-case digits.
String printNumber(int n, int base) {
  if (base < 2) base = 10;
  final big = n < 0 ? BigInt.from(n).toUnsigned(64) : BigInt.from(n);
  return big.toRadixString(base).toUpperCase();
}

/// `Print::print` for an integer of type [ty] with a base argument.
String printInt(int v, IntType ty, int base) {
  if (base == 0) return String.fromCharCode(v & 0xFF);
  if (ty.bits == 64) {
    if (base == 10 && ty.signed && v < 0) return '-${printNumber(-v, 10)}';
    return printNumber(v, base);
  }
  if (ty.signed && base == 10 && v < 0) {
    return '-${printNumber((-v) & 0xFFFFFFFF, 10)}';
  }
  return printNumber(v & 0xFFFFFFFF, base);
}

/// `Print::printFloat`, done in the board's `double`, which is a 32-bit
/// float on AVR boards.
String printFloat(double number, int digits, Board board) {
  // The ESP8266 core prints through dtostrf, which never says "ovf".
  if (board.id == 'esp8266') return _espDtostrf(number, 0, digits);
  final f32 = board.doubleBits == 32;
  double r(double x) => f32 ? toF32(x) : x;
  number = r(number);
  if (number.isNaN) return 'nan';
  if (number.isInfinite) return 'inf';
  if (number > 4294967040.0) return 'ovf';
  if (number < -4294967040.0) return 'ovf';
  final sb = StringBuffer();
  if (number < 0.0) {
    sb.write('-');
    number = -number;
  }
  digits &= 0xFF;
  var rounding = 0.5;
  for (var i = 0; i < digits; i++) {
    rounding = r(rounding / 10.0);
  }
  number = r(number + rounding);
  final intPart = number.truncate() & 0xFFFFFFFF;
  var remainder = r(number - r(intPart.toDouble()));
  sb.write(intPart);
  if (digits > 0) sb.write('.');
  while (digits-- > 0) {
    remainder = r(remainder * 10.0);
    final toPrint = remainder.truncate();
    sb.write(toPrint);
    remainder = r(remainder - toPrint);
  }
  return sb.toString();
}

/// `dtostrf(value, width, prec)`: at least [width] characters, right
/// aligned, with [prec] digits after the point.
String dtostrf(double value, int width, int prec, Board board) {
  if (board.isAvr) {
    final v = toF32(value);
    String body;
    if (v.isNaN) {
      body = 'nan';
    } else if (v.isInfinite) {
      body = v > 0 ? 'inf' : '-inf';
    } else {
      body = v.toStringAsFixed(prec.clamp(0, 20));
      if (body.startsWith('-') && double.parse(body) == 0) {
        body = '-${body.substring(1)}';
      }
    }
    return body.padLeft(width);
  }
  return _espDtostrf(value, width, prec);
}

/// The dtostrf of the ESP32, ESP8266 and Pico cores.
String _espDtostrf(double number, int width, int prec) {
  if (number.isNaN) return 'nan';
  if (number.isInfinite) return 'inf';
  final sb = StringBuffer();
  var fillme = width;
  if (prec > 0) fillme -= prec + 1;
  var negative = false;
  if (number < 0.0) {
    negative = true;
    fillme--;
    number = -number;
  }
  var rounding = 2.0;
  for (var i = 0; i < prec; i++) {
    rounding *= 10.0;
  }
  rounding = 1.0 / rounding;
  number += rounding;
  var tenpow = 1.0;
  var digitcount = 1;
  while (number >= 10.0 * tenpow) {
    tenpow *= 10.0;
    digitcount++;
  }
  number /= tenpow;
  fillme -= digitcount;
  while (fillme-- > 0) {
    sb.write(' ');
  }
  if (negative) sb.write('-');
  digitcount += prec;
  while (digitcount-- > 0) {
    var digit = number.truncate().toSigned(8);
    if (digit > 9) digit = 9;
    sb.writeCharCode(0x30 | (digit & 0xFF));
    if (digitcount == prec && prec > 0) sb.write('.');
    number -= digit;
    number *= 10.0;
  }
  return sb.toString();
}

/// `itoa`, `ltoa`, `utoa` and `ultoa` as the String constructors use them:
/// lower-case digits. On AVR a negative value in a base other than 10 is
/// shown as its unsigned bits; the ESP32 core shows a minus sign.
String integerToText(int v, IntType ty, int base, Board board) {
  if (base < 2 || base > 36) return '';
  if (ty.bits == 64 && !ty.signed) {
    return (v < 0 ? BigInt.from(v).toUnsigned(64) : BigInt.from(v))
        .toRadixString(base);
  }
  if (base == 10 || !ty.signed || v >= 0) {
    if (!ty.signed && v < 0) {
      return BigInt.from(v).toUnsigned(64).toRadixString(base);
    }
    return v.toRadixString(base);
  }
  // The ESP8266's ltoa goes through itoa, so a negative long prints its
  // unsigned bits there as on the AVR.
  if (board.isAvr || board.id == 'esp8266' || !ty.name.contains('long')) {
    final bits = ty.bits < board.intBits ? board.intBits : ty.bits;
    return (v & ((1 << bits) - 1)).toRadixString(base);
  }
  return '-${(-v).toRadixString(base)}';
}
