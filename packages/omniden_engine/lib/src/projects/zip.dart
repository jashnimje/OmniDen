/// A small zip writer and reader for project exports: stored and deflated
/// entries, no encryption, no zip64. A project export is a few megabytes of
/// text and photos, well inside the plain format's 4 GB limits.
library;

import 'dart:convert';
import 'dart:io' show ZLibDecoder, ZLibEncoder;
import 'dart:typed_data';

/// One file in a zip, by its path inside it (`code/v1/sketch.ino`).
class ZipEntry {
  ZipEntry(this.path, this.bytes);

  ZipEntry.text(this.path, String text) : bytes = utf8.encode(text);

  final String path;
  final List<int> bytes;

  String get text => utf8.decode(bytes, allowMalformed: true);
}

/// Why bytes are not a zip this reader can open.
class ZipFormatException implements Exception {
  const ZipFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

/// The CRC-32 a zip keeps of each file.
int crc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}

/// The DOS date and time a zip entry carries, for [at].
(int time, int date) _dosTime(DateTime at) => (
  (at.hour << 11) | (at.minute << 5) | (at.second ~/ 2),
  ((at.year - 1980).clamp(0, 127) << 9) | (at.month << 5) | at.day,
);

/// [entries] as one zip, each deflated when that is smaller. Every entry
/// is dated [at], so the same files always give the same bytes.
Uint8List writeZip(List<ZipEntry> entries, {DateTime? at}) {
  final (time, date) = _dosTime(at ?? DateTime.utc(2026));
  final out = BytesBuilder(copy: false);
  final central = BytesBuilder(copy: false);
  final seen = <String>{};
  for (final e in entries) {
    if (!seen.add(e.path)) {
      throw ArgumentError('${e.path} is in the zip twice');
    }
    final name = utf8.encode(e.path);
    final crc = crc32(e.bytes);
    final deflated = ZLibEncoder(raw: true, level: 6).convert(e.bytes);
    final stored = deflated.length >= e.bytes.length;
    final data = stored ? e.bytes : deflated;
    final offset = out.length;
    final local = ByteData(30)
      ..setUint32(0, 0x04034b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      // Bit 11: the name is UTF-8.
      ..setUint16(6, 0x0800, Endian.little)
      ..setUint16(8, stored ? 0 : 8, Endian.little)
      ..setUint16(10, time, Endian.little)
      ..setUint16(12, date, Endian.little)
      ..setUint32(14, crc, Endian.little)
      ..setUint32(18, data.length, Endian.little)
      ..setUint32(22, e.bytes.length, Endian.little)
      ..setUint16(26, name.length, Endian.little)
      ..setUint16(28, 0, Endian.little);
    out
      ..add(local.buffer.asUint8List())
      ..add(name)
      ..add(data);
    final dir = ByteData(46)
      ..setUint32(0, 0x02014b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint16(6, 20, Endian.little)
      ..setUint16(8, 0x0800, Endian.little)
      ..setUint16(10, stored ? 0 : 8, Endian.little)
      ..setUint16(12, time, Endian.little)
      ..setUint16(14, date, Endian.little)
      ..setUint32(16, crc, Endian.little)
      ..setUint32(20, data.length, Endian.little)
      ..setUint32(24, e.bytes.length, Endian.little)
      ..setUint16(28, name.length, Endian.little)
      ..setUint32(42, offset, Endian.little);
    central
      ..add(dir.buffer.asUint8List())
      ..add(name);
  }
  final dirStart = out.length;
  final dirBytes = central.takeBytes();
  out.add(dirBytes);
  final end = ByteData(22)
    ..setUint32(0, 0x06054b50, Endian.little)
    ..setUint16(8, entries.length, Endian.little)
    ..setUint16(10, entries.length, Endian.little)
    ..setUint32(12, dirBytes.length, Endian.little)
    ..setUint32(16, dirStart, Endian.little);
  out.add(end.buffer.asUint8List());
  return out.takeBytes();
}

/// The files in the zip [bytes], in the order its directory lists them.
/// Folders are left out. Throws [ZipFormatException] for anything else.
List<ZipEntry> readZip(List<int> bytes) {
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final view = ByteData.sublistView(data);
  // The end record sits in the last 22 bytes, before a comment of up to
  // 64 KB.
  var end = -1;
  for (var i = data.length - 22; i >= 0 && i >= data.length - 22 - 65535; i--) {
    if (view.getUint32(i, Endian.little) == 0x06054b50) {
      end = i;
      break;
    }
  }
  if (end < 0) throw const ZipFormatException('it is not a zip file');
  final count = view.getUint16(end + 10, Endian.little);
  var p = view.getUint32(end + 16, Endian.little);
  final entries = <ZipEntry>[];
  for (var n = 0; n < count; n++) {
    if (p + 46 > data.length ||
        view.getUint32(p, Endian.little) != 0x02014b50) {
      throw const ZipFormatException('its list of files is damaged');
    }
    final flags = view.getUint16(p + 8, Endian.little);
    final method = view.getUint16(p + 10, Endian.little);
    final crc = view.getUint32(p + 16, Endian.little);
    final packed = view.getUint32(p + 20, Endian.little);
    final size = view.getUint32(p + 24, Endian.little);
    final nameLength = view.getUint16(p + 28, Endian.little);
    final extraLength = view.getUint16(p + 30, Endian.little);
    final commentLength = view.getUint16(p + 32, Endian.little);
    final local = view.getUint32(p + 42, Endian.little);
    final name = utf8.decode(
      data.sublist(p + 46, p + 46 + nameLength),
      allowMalformed: true,
    );
    p += 46 + nameLength + extraLength + commentLength;
    if ((flags & 1) != 0) {
      throw ZipFormatException('$name is encrypted');
    }
    if (name.endsWith('/')) continue;
    if (local + 30 > data.length ||
        view.getUint32(local, Endian.little) != 0x04034b50) {
      throw ZipFormatException('$name is damaged');
    }
    final start =
        local +
        30 +
        view.getUint16(local + 26, Endian.little) +
        view.getUint16(local + 28, Endian.little);
    if (start + packed > data.length) {
      throw ZipFormatException('$name is cut short');
    }
    final raw = data.sublist(start, start + packed);
    final List<int> body;
    switch (method) {
      case 0:
        body = raw;
      case 8:
        try {
          body = ZLibDecoder(raw: true).convert(raw);
        } on FormatException {
          throw ZipFormatException('$name is damaged');
        }
      default:
        throw ZipFormatException('$name is packed in a way this cannot read');
    }
    if (body.length != size || crc32(body) != crc) {
      throw ZipFormatException('$name is damaged');
    }
    entries.add(ZipEntry(name, body));
  }
  return entries;
}
