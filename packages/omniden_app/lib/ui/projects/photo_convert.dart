/// HEIC and HEIF photos, the format iPhones and many Android cameras save
/// in, turned into JPEG on the device before they reach the engine, which
/// reads JPEG, PNG, WebP and GIF. The engine then turns the photo upright,
/// shrinks it and takes out its location, as it does every photo.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:omniden_engine/omniden_engine.dart' show isHeifPhoto;

/// Why a photo could not be turned into JPEG here, in words for a person.
class PhotoConvertException implements Exception {
  const PhotoConvertException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Turns a HEIF photo into JPEG.
abstract interface class PhotoConverter {
  Future<Uint8List> toJpeg(Uint8List heif);
}

/// What a person sees when this device cannot read the photo.
const cannotReadHeic =
    'This device cannot read HEIC photos. Save the photo as JPEG, or add '
    'it from a phone or a Mac, which read HEIC.';

/// The device's own decoder: ImageIO through `sips` on a Mac, and the
/// platform decoder Flutter uses on iOS and Android (Android 9 and later
/// read HEIF). Windows and Linux have no HEIC decoder, so they say so.
class PlatformPhotoConverter implements PhotoConverter {
  const PlatformPhotoConverter();

  @override
  Future<Uint8List> toJpeg(Uint8List heif) {
    if (Platform.isMacOS) return _viaSips(heif);
    if (Platform.isIOS || Platform.isAndroid) return viaPlatformCodec(heif);
    throw const PhotoConvertException(cannotReadHeic);
  }

  /// macOS's `sips`, which reads HEIC through ImageIO, the codec Photos
  /// and Preview use. Its EXIF, location included, is carried over to the
  /// JPEG, and the engine takes it out.
  static Future<Uint8List> _viaSips(Uint8List heif) async {
    final dir = await Directory.systemTemp.createTemp('heic');
    try {
      final from = File('${dir.path}/photo.heic')..writeAsBytesSync(heif);
      final to = '${dir.path}/photo.jpg';
      final r = await Process.run('/usr/bin/sips', [
        '-s',
        'format',
        'jpeg',
        from.path,
        '--out',
        to,
      ]);
      if (r.exitCode != 0 || !File(to).existsSync()) {
        throw const PhotoConvertException(cannotReadHeic);
      }
      return File(to).readAsBytesSync();
    } on ProcessException {
      throw const PhotoConvertException(cannotReadHeic);
    } finally {
      await dir.delete(recursive: true);
    }
  }
}

/// The longest side the platform decoder is asked for, so a 48 megapixel
/// photo is never held whole: the engine's own limit.
const convertLongSide = 2048;

/// [heif] decoded by the platform's codec at no more than
/// [convertLongSide] on its long side, then saved as JPEG. The pixels carry
/// no metadata, so nothing of where it was taken comes with them.
Future<Uint8List> viaPlatformCodec(Uint8List heif) async {
  final ui.ImageDescriptor descriptor;
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(heif);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
  } on Exception {
    throw const PhotoConvertException(cannotReadHeic);
  }
  final long = math.max(descriptor.width, descriptor.height);
  final scale = long > convertLongSide ? convertLongSide / long : 1.0;
  final codec = await descriptor.instantiateCodec(
    targetWidth: (descriptor.width * scale).round(),
    targetHeight: (descriptor.height * scale).round(),
  );
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final (width, height) = (image.width, image.height);
  image.dispose();
  codec.dispose();
  descriptor.dispose();
  if (rgba == null) throw const PhotoConvertException(cannotReadHeic);
  final pixels = rgba.buffer.asUint8List();
  // Saving a big photo as JPEG takes a moment, so not on the screen's
  // isolate.
  return Isolate.run(() => jpegOf(pixels, width, height));
}

/// RGBA [pixels] as a JPEG.
Uint8List jpegOf(Uint8List pixels, int width, int height) => img.encodeJpg(
  img.Image.fromBytes(
    width: width,
    height: height,
    bytes: pixels.buffer,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  ),
  quality: 90,
);

/// The converter the photo pages use. Tests stand in for it.
final photoConverterProvider = Provider<PhotoConverter>(
  (ref) => const PlatformPhotoConverter(),
);

/// [bytes] as the engine reads them: a HEIF photo turned into JPEG, and
/// anything else as it is. Throws [PhotoConvertException] where this
/// device cannot read it.
Future<Uint8List> photoForEngine(
  PhotoConverter converter,
  List<int> bytes,
) async {
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  if (!isHeifPhoto(data)) return data;
  return converter.toJpeg(data);
}
