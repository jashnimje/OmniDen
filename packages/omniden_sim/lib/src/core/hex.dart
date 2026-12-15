/// Intel HEX, the format arduino-cli writes a compiled sketch in.
library;

import 'dart:typed_data';

/// Parses Intel HEX [text] into a flash image of [size] bytes, unused bytes
/// 0xff as in erased flash. Handles data, end-of-file, extended segment and
/// extended linear address records, and checks every checksum.
Uint8List parseIntelHex(String text, {int size = 0x8000}) {
  final flash = Uint8List(size)..fillRange(0, size, 0xff);
  var base = 0;
  var line = 0;
  for (final raw in text.split('\n')) {
    line++;
    final l = raw.trim();
    if (l.isEmpty) continue;
    if (!l.startsWith(':') || l.length < 11 || l.length.isEven) {
      throw FormatException('Line $line is not an Intel HEX record.', raw);
    }
    final bytes = <int>[
      for (var i = 1; i < l.length; i += 2)
        int.parse(l.substring(i, i + 2), radix: 16),
    ];
    final count = bytes[0];
    if (bytes.length != count + 5) {
      throw FormatException('Line $line has the wrong length.', raw);
    }
    if (bytes.fold<int>(0, (a, b) => a + b) & 0xff != 0) {
      throw FormatException('Line $line has a bad checksum.', raw);
    }
    final addr = (bytes[1] << 8) | bytes[2];
    final type = bytes[3];
    final data = bytes.sublist(4, 4 + count);
    switch (type) {
      case 0:
        final at = base + addr;
        if (at + count > size) {
          throw FormatException(
            'Line $line writes past the ${size ~/ 1024} KB of flash.',
            raw,
          );
        }
        flash.setAll(at, data);
      case 1:
        return flash;
      case 2:
        base = ((data[0] << 8) | data[1]) << 4;
      case 4:
        base = ((data[0] << 8) | data[1]) << 16;
      case 3 || 5:
        break;
      default:
        throw FormatException('Line $line has unknown record type $type.', raw);
    }
  }
  return flash;
}
