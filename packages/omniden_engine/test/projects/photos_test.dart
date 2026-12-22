import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:omniden_engine/src/projects/photos.dart';
import 'package:test/test.dart';

/// A [width] by [height] photo, grey, with a red block in its top left
/// corner, so a test can tell which way up it is.
img.Image _photo(int width, int height) {
  final p = img.Image(width: width, height: height);
  img.fill(p, color: img.ColorRgb8(128, 128, 128));
  img.fillRect(
    p,
    x1: 0,
    y1: 0,
    x2: 30,
    y2: 30,
    color: img.ColorRgb8(255, 0, 0),
  );
  return p;
}

/// A photo taken somewhere: its EXIF carries a location and a camera.
Uint8List _located(img.Image p) {
  p.exif.gpsIfd.setGpsLocation(latitude: 12.9716, longitude: 77.5946);
  p.exif.imageIfd.make = 'Some camera';
  return img.encodeJpg(p);
}

bool _red(img.Pixel px) => px.r > 180 && px.g < 90 && px.b < 90;

void main() {
  test('a photo larger than the long side shrinks to it, keeping its '
      'shape', () {
    final wide = keepPhoto(img.encodeJpg(_photo(3000, 1000)));
    expect((wide.width, wide.height), (2048, 683));
    expect(wide.type, 'jpg');
    final tall = keepPhoto(img.encodePng(_photo(900, 4000)));
    expect((tall.width, tall.height), (461, 2048));
    expect(tall.type, 'png');
    final back = img.decodeImage(tall.bytes)!;
    expect((back.width, back.height), (461, 2048));
  });

  test('a photo within the long side keeps its size', () {
    final k = keepPhoto(img.encodeJpg(_photo(640, 480)));
    expect((k.width, k.height), (640, 480));
  });

  test('the EXIF orientation is applied, so the photo is upright with no '
      'orientation left to read', () {
    final p = _photo(300, 100);
    // 6: the camera was turned a quarter clockwise.
    p.exif.imageIfd.orientation = 6;
    final k = keepPhoto(img.encodeJpg(p));
    expect((k.width, k.height), (100, 300));
    final back = img.decodeJpg(k.bytes)!;
    expect(back.exif.imageIfd.hasOrientation, isFalse);
    // The red corner, top left as shot, is top right once turned.
    expect(_red(back.getPixel(90, 10)), isTrue);
    expect(_red(back.getPixel(10, 10)), isFalse);
  });

  test('the location and every other EXIF entry are taken out', () {
    final shot = _located(_photo(400, 300));
    expect(img.decodeJpg(shot)!.exif.gpsIfd.hasGPSLatitude, isTrue);
    expect(hasMetadata(shot), isTrue);
    final k = keepPhoto(shot);
    final back = img.decodeJpg(k.bytes)!;
    expect(back.exif.gpsIfd.hasGPSLatitude, isFalse);
    expect(back.exif.gpsIfd.hasGPSLongitude, isFalse);
    expect(back.exif.isEmpty, isTrue);
    expect(hasMetadata(k.bytes), isFalse);
  });

  test('a small photo with no metadata is kept byte for byte, so sharing '
      'and bringing it back loses nothing', () {
    final clean = img.encodePng(_photo(200, 100));
    expect(hasMetadata(clean), isFalse);
    expect(keepPhoto(clean).bytes, clean);
    final once = keepPhoto(_located(_photo(200, 100))).bytes;
    expect(keepPhoto(once).bytes, once);
  });

  test('a PNG with text chunks is saved again without them', () {
    final p = _photo(50, 50)..textData = {'Location': '12.97 N, 77.59 E'};
    final withText = img.encodePng(p);
    expect(hasMetadata(withText), isTrue);
    final k = keepPhoto(withText);
    expect(hasMetadata(k.bytes), isFalse);
    expect(img.decodePng(k.bytes)!.textData, anyOf(isNull, isEmpty));
  });

  test('a HEIC photo is told apart and refused with how to convert it', () {
    // A real HEIC, made from a PNG with macOS's sips.
    final heic = File('test/fixtures/small.heic').readAsBytesSync();
    expect(isHeifPhoto(heic), isTrue);
    expect(isHeifPhoto(img.encodeJpg(_photo(10, 10))), isFalse);
    expect(isHeifPhoto(const [1, 2, 3]), isFalse);
    expect(
      () => keepPhoto(heic),
      throwsA(
        isA<PhotoException>().having(
          (e) => e.message,
          'message',
          allOf(contains('HEIC'), contains('sips -s format jpeg')),
        ),
      ),
    );
  });

  test('bytes no decoder reads are refused with the reason', () {
    expect(
      () => keepPhoto([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65]),
      throwsA(
        isA<PhotoException>().having(
          (e) => e.message,
          'message',
          contains('location could not be taken out'),
        ),
      ),
    );
  });
}
