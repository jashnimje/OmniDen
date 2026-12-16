@Timeout(Duration(seconds: 120))
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/devices/adb/adb_key.dart';
import 'package:test/test.dart';

import '../devices/adb/fake_adbd.dart';

/// The one remote (`remote.*`) on a TV that takes the network debugger
/// and has no remote pairing: keys, typing, apps, power and links go over
/// ADB shell commands, checked against a fake adbd on loopback.
void main() {
  late Directory home;
  late InMemorySecretStore secrets;
  late FakeAdbd adbd;
  late OmniEngine engine;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_remote_adb_round1');
    secrets = InMemorySecretStore();
    await secrets.write(adbHostKeySecret, AdbHostKey.generateSync().toPem());
    adbd = await FakeAdbd.start();
    engine = await OmniEngine.open(
      home: home,
      secrets: secrets,
      discoveryTargets: () async => const [],
    );
    final added = await engine.handle('device.add', {
      'id': 'den_tv',
      'name': 'Den TV',
      'driver': 'android_tv_adb',
      'host': InternetAddress.loopbackIPv4.address,
      'port': adbd.port,
    });
    expect(added['ok'], isTrue, reason: '$added');
  });

  tearDown(() async {
    await engine.close();
    await adbd.close();
    await home.delete(recursive: true);
  });

  Future<Map<String, Object?>> ok(
    String command,
    Map<String, Object?> args,
  ) async {
    final reply = await engine.handle(command, args);
    expect(reply['ok'], isTrue, reason: '$command $args -> $reply');
    return reply;
  }

  Future<Map<String, Object?>> fails(
    String command,
    Map<String, Object?> args,
    String type,
  ) async {
    final reply = await engine.handle(command, args);
    expect(reply['ok'], isFalse, reason: '$command $args -> $reply');
    final error = Map<String, Object?>.from(reply['error'] as Map);
    expect(error['type'], type, reason: '$error');
    return error;
  }

  test('info offers to pair the remote too, and types any language through '
      'the helper', () async {
    final info = await ok('remote.info', {'id': 'den_tv'});
    expect(info['kind'], 'adb');
    expect(info['route'], 'adb');
    expect(info['remotePairable'], isTrue);
    expect(info['anyLanguage'], isTrue);
    expect(info['powerOn'], isTrue);
    expect(info['keys'], containsAll(['up', 'ok', 'back', 'home', 'mute']));
  });

  test('a key goes out as a key event', () async {
    final reply = await ok('remote.key', {'id': 'den_tv', 'key': 'up'});
    expect(reply['route'], 'adb');
    expect(adbd.commands.where((c) => c.contains('keyevent')), [
      contains('19'),
    ]);
  });

  test('plain text is typed over ADB, and other scripts say how to type '
      'them', () async {
    await ok('remote.text', {
      'id': 'den_tv',
      'text': 'hello there',
      'enter': true,
    });
    expect(adbd.commands.where((c) => c.contains('input text')), [
      contains('hello'),
    ]);
    expect(
      adbd.commands.where((c) => c.contains('keyevent')).last,
      contains('66'),
      reason: 'Enter after it',
    );

    // Other scripts go through the helper app, which this TV lacks.
    final error = await fails('remote.text', {
      'id': 'den_tv',
      'text': 'नमस्ते',
    }, 'not_ready');
    expect(error['message'], contains('helper'));
  });

  test('power on wakes it and power off puts it to sleep', () async {
    Iterable<String> keys() =>
        adbd.commands.where((c) => c.contains('keyevent'));
    await ok('remote.power', {'id': 'den_tv', 'on': true});
    expect(keys().last, contains('224'), reason: 'KEYCODE_WAKEUP');
    await ok('remote.power', {'id': 'den_tv', 'on': false});
    expect(keys().last, contains('223'), reason: 'KEYCODE_SLEEP');
  });

  test('a link opens through the TV, and a launch with nothing is '
      'refused', () async {
    final before = adbd.commands.length;
    await ok('remote.launch', {
      'id': 'den_tv',
      'link': 'https://example.com/watch?v=1',
    });
    expect(
      adbd.commands.skip(before).join(' '),
      contains('https://example.com/watch?v=1'),
    );
    await fails('remote.launch', {'id': 'den_tv'}, 'invalid');
  });

  test('remote.pair on a TV over ADB starts the code pairing, '
      'and says it could not be reached when nothing answers', () async {
    final error = await fails('remote.pair', {'id': 'den_tv'}, 'timeout');
    expect(error['message'], contains('Den TV'));
  });
}
