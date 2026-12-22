/// A build log photo as the engine keeps it: turned upright by its EXIF
/// orientation, shrunk to [photoLongSide] pixels on its long side, and
/// saved again with no EXIF at all, so where it was taken never leaves the
/// device in a backup or a shared project.
library;

import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// The longest side a kept photo has, in pixels.
const photoLongSide = 2048;

/// The JPEG quality a photo is saved again at.
const photoJpegQuality = 88;

/// A photo ready to keep: its bytes, `jpg` or `png`, and its size.
typedef KeptPhoto = ({Uint8List bytes, String type, int width, int height});

/// Why bytes are not a photo this can keep.
class PhotoException implements Exception {
  const PhotoException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The brands an ISO media file names in its `ftyp` box when it holds a
/// HEIF image (HEIC is HEIF with HEVC inside) or an AVIF.
const _heifBrands = {
  'heic',
  'heix',
  'heim',
  'heis',
  'hevc',
  'hevx',
  'hevm',
  'hevs',
  'mif1',
  'msf1',
  'avif',
  'avis',
};

/// Whether [bytes] are a HEIC, HEIF or AVIF photo, which iPhones and many
/// Android cameras save and which no decoder here reads: the app turns
/// one into JPEG first, and the CLI says how.
bool isHeifPhoto(List<int> bytes) {
  if (bytes.length < 12) return false;
  if (String.fromCharCodes(bytes.sublist(4, 8)) != 'ftyp') return false;
  return _heifBrands.contains(String.fromCharCodes(bytes.sublist(8, 12)));
}

/// What the engine says to a HEIC photo.
const heifRefused =
    'this is a HEIC or HEIF photo, which Omni Den reads only once it is '
    'JPEG: the app turns one into JPEG as it is added, and from the CLI '
    'convert it first (on a Mac: sips -s format jpeg photo.heic --out '
    'photo.jpg)';

/// [bytes] as a photo to keep. A PNG or a GIF stays lossless as PNG, and
/// everything else is saved as JPEG. Throws [PhotoException] for bytes no
/// decoder here reads, such as HEIC, since their location could not be
/// taken out.
KeptPhoto keepPhoto(List<int> bytes) {
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  if (isHeifPhoto(data)) throw const PhotoException(heifRefused);
  final decoder = img.findDecoderForData(data);
  final decoded = decoder?.decode(data);
  if (decoder == null || decoded == null) {
    throw const PhotoException(
      'this photo is in a format Omni Den cannot read, so its location '
      'could not be taken out: pick a JPEG or PNG',
    );
  }
  final lossless = decoder is img.PngDecoder || decoder is img.GifDecoder;
  final kept = decoder is img.JpegDecoder || decoder is img.PngDecoder;
  // A JPEG or PNG already small enough with no EXIF is kept byte for byte,
  // so a photo shared on and brought back loses nothing to saving again.
  if (kept &&
      decoded.exif.isEmpty &&
      !hasMetadata(data) &&
      (decoded.width > decoded.height ? decoded.width : decoded.height) <=
          photoLongSide) {
    return (
      bytes: data,
      type: lossless ? 'png' : 'jpg',
      width: decoded.width,
      height: decoded.height,
    );
  }
  var photo = img.bakeOrientation(decoded);
  final long = photo.width > photo.height ? photo.width : photo.height;
  if (long > photoLongSide) {
    photo = photo.width >= photo.height
        ? img.copyResize(
            photo,
            width: photoLongSide,
            interpolation: img.Interpolation.average,
          )
        : img.copyResize(
            photo,
            height: photoLongSide,
            interpolation: img.Interpolation.average,
          );
  }
  // Nothing of the EXIF or a PNG's text stays: not the location, the
  // camera or the time.
  photo
    ..exif = img.ExifData()
    ..textData = null;
  return (
    bytes: lossless
        ? img.encodePng(photo)
        : img.encodeJpg(photo, quality: photoJpegQuality),
    type: lossless ? 'png' : 'jpg',
    width: photo.width,
    height: photo.height,
  );
}

/// Whether a JPEG or PNG carries a block of metadata of any kind: EXIF,
/// XMP or IPTC in a JPEG's APP1 to APP15 segments, or text or EXIF chunks
/// in a PNG. Any of them can hold where a photo was taken, so a photo with
/// one is always saved again without it.
bool hasMetadata(Uint8List b) {
  if (b.length > 4 && b[0] == 0xFF && b[1] == 0xD8) {
    var i = 2;
    while (i + 4 <= b.length && b[i] == 0xFF) {
      final marker = b[i + 1];
      // The scan starts: no metadata segment comes after it.
      if (marker == 0xDA) return false;
      if (marker >= 0xE1 && marker <= 0xEF) return true;
      i += 2 + ((b[i + 2] << 8) | b[i + 3]);
    }
    return false;
  }
  if (b.length > 8 && b[0] == 0x89 && b[1] == 0x50) {
    const text = {'eXIf', 'tEXt', 'iTXt', 'zTXt'};
    var i = 8;
    while (i + 8 <= b.length) {
      final length =
          (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3];
      final type = String.fromCharCodes(b.sublist(i + 4, i + 8));
      if (text.contains(type)) return true;
      if (type == 'IEND') return false;
      i += 12 + length;
    }
    return false;
  }
  return true;
}

/// [keepPhoto] on an isolate of its own, since a phone's 12 megapixel
/// photo takes a moment to decode.
Future<KeptPhoto> keepPhotoIsolated(List<int> bytes) =>
    Isolate.run(() => keepPhoto(bytes));
