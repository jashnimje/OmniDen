import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:omniden_app/ui/projects/photo_convert.dart';
import 'package:omniden_engine/omniden_engine.dart' show isHeifPhoto;
import 'package:omniden_engine/src/projects/photos.dart' show keepPhoto;

import 'heic_sample.dart';

/// [jpeg] as HEIC, by macOS's own sips, as an iPhone would save it.
Future<Uint8List> _asHeic(Uint8List jpeg) async {
  final dir = await Directory.systemTemp.createTemp('heic_test');
  try {
    File('${dir.path}/in.jpg').writeAsBytesSync(jpeg);
    final r = await Process.run('/usr/bin/sips', [
      '-s',
      'format',
      'heic',
      '${dir.path}/in.jpg',
      '--out',
      '${dir.path}/out.heic',
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return File('${dir.path}/out.heic').readAsBytesSync();
  } finally {
    await dir.delete(recursive: true);
  }
}

void main() {
  final onMac = Platform.isMacOS && File('/usr/bin/sips').existsSync();
  const converter = PlatformPhotoConverter();

  test(
    'only a HEIF photo is converted, anything else passes as it is',
    () async {
      final png = Uint8List.fromList(
        img.encodePng(img.Image(width: 4, height: 4)),
      );
      final fake = _Counting();
      expect(await photoForEngine(fake, png), same(png));
      expect(fake.calls, 0);
      await photoForEngine(fake, heicSample);
      expect(fake.calls, 1);
    },
  );

  test(
    'on a Mac, a HEIC photo becomes a JPEG through the system codec',
    () async {
      final jpeg = await converter.toJpeg(heicSample);
      expect(isHeifPhoto(jpeg), isFalse);
      final back = img.decodeJpg(jpeg)!;
      expect((back.width, back.height), (48, 64));
    },
    skip: onMac ? null : 'sips is macOS only',
  );

  test('a located photo saved as HEIC, converted here and kept by the '
      'engine, has no location left', () async {
    final shot = img.Image(width: 300, height: 200);
    shot.exif.gpsIfd.setGpsLocation(latitude: 12.97, longitude: 77.59);
    final heic = await _asHeic(img.encodeJpg(shot));
    expect(isHeifPhoto(heic), isTrue);
    final jpeg = await converter.toJpeg(heic);
    final kept = keepPhoto(jpeg);
    final stored = img.decodeJpg(kept.bytes)!;
    expect(stored.exif.gpsIfd.hasGPSLatitude, isFalse);
    expect(stored.exif.isEmpty, isTrue);
    expect((kept.width, kept.height), (300, 200));
  }, skip: onMac ? null : 'sips is macOS only');

  testWidgets('the phone path decodes with the platform codec at no more '
      'than 2048 pixels and saves JPEG', (tester) async {
    // Flutter's test codec reads PNG, not HEIC, so the size and the saving
    // are proved here and the HEIC decode on a phone by the device test.
    final big = Uint8List.fromList(
      img.encodePng(img.Image(width: 3000, height: 1000)),
    );
    final jpeg = (await tester.runAsync(() => viaPlatformCodec(big)))!;
    final back = img.decodeJpg(jpeg)!;
    expect((back.width, back.height), (2048, 683));
    expect(back.exif.isEmpty, isTrue);
  });

  testWidgets('bytes the platform codec cannot read say so in words', (
    tester,
  ) async {
    Object? error;
    await tester.runAsync(() async {
      try {
        await viaPlatformCodec(Uint8List.fromList([1, 2, 3, 4]));
      } catch (e) {
        error = e;
      }
    });
    expect(
      error,
      isA<PhotoConvertException>().having(
        (e) => e.message,
        'message',
        cannotReadHeic,
      ),
    );
  });
}

class _Counting implements PhotoConverter {
  var calls = 0;

  @override
  Future<Uint8List> toJpeg(Uint8List heif) async {
    calls++;
    return heif;
  }
}
