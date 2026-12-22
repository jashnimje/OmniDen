import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:omniden_app/ui/projects/photo_convert.dart';
import 'package:omniden_engine/omniden_engine.dart';

import '../test/projects/heic_sample.dart';

/// A HEIC photo, as an iPhone or an Android camera saves one, turned into
/// JPEG by this device's own decoder and kept by a real engine without its
/// metadata. Run on a phone or the emulator: Flutter's test codec on a
/// computer does not read HEIC.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a HEIC photo becomes JPEG on the device and joins a project', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final jpeg = await const PlatformPhotoConverter().toJpeg(heicSample);
      expect(isHeifPhoto(jpeg), isFalse);
      final back = img.decodeJpg(jpeg)!;
      expect((back.width, back.height), (48, 64));

      final home = await Directory.systemTemp.createTemp('omni_heic');
      final engine = await OmniEngine.open(
        home: home,
        secrets: InMemorySecretStore(),
      );
      try {
        expect(
          (await engine.handle('project.new', {'board': 'uno'}))['ok'],
          isTrue,
        );
        final added = await engine.handle('project.photo.add', {
          'id': 'p1',
          'entry': 'l1',
          'data': base64Encode(jpeg),
        });
        expect(added['ok'], isTrue, reason: '$added');
        final raw = await engine.handle('project.photo.add', {
          'id': 'p1',
          'entry': 'l1',
          'data': base64Encode(heicSample),
        });
        expect((raw['error'] as Map)['message'], contains('HEIC'));
      } finally {
        await engine.close();
        await home.delete(recursive: true);
      }
    });
  });
}
