@Timeout(Duration(seconds: 120))
library;

import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/devices/adb/adb_key.dart';
import 'package:omniden_engine/src/devices/atv/atv_identity.dart';
import 'package:test/test.dart';

import '../devices/atv/fake_atv.dart';

/// A TV on loopback whose pairing service sits one port above its remote,
/// where the engine looks for it.
Future<FakeAndroidTv> _adjacentTv(AdbHostKey key, String clientPem) async {
  for (var i = 0; i < 20; i++) {
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close();
    if (port >= 65535) continue;
    try {
      return await FakeAndroidTv.start(
        key: key,
        clientCertificatePem: clientPem,
        remotePort: port,
        pairingPort: port + 1,
      );
    } on SocketException {
      // One of the two was taken: try another pair.
    }
  }
  throw StateError('no two free ports side by side');
}

/// `device.pair` by the code on screen and every `remote.*` command on a
/// TV paired that way, through the engine against a fake TV on loopback.
void main() {
  late AdbHostKey clientKey;
  late AdbHostKey tvKey;
  late Directory home;
  late InMemorySecretStore secrets;
  late FakeAndroidTv tv;
  late OmniEngine engine;

  setUpAll(() {
    clientKey = AdbHostKey.generateSync();
    tvKey = AdbHostKey.generateSync();
  });

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_remote_round1');
    secrets = InMemorySecretStore();
    final identity = await loadOrCreateAtvIdentity(
      secrets,
      generate: () async => clientKey,
    );
    tv = await _adjacentTv(tvKey, identity.certificatePem);
    engine = await OmniEngine.open(
      home: home,
      secrets: secrets,
      discoveryTargets: () async => const [],
    );
    final added = await engine.handle('device.add', {
      'id': 'den_tv',
      'name': 'Den TV',
      'driver': 'android_tv_remote',
      'host': InternetAddress.loopbackIPv4.address,
      'port': tv.remotePort,
    });
    expect(added['ok'], isTrue, reason: '$added');
  });

  tearDown(() async {
    await engine.close();
    await tv.close();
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

  Future<void> until(bool Function() done) async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (!done() && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue);
  }

  Future<void> pair() async {
    final started = await ok('device.pair', {'id': 'den_tv'});
    expect(started['needsCode'], isTrue);
    final code = await tv.codeShown.future.timeout(const Duration(seconds: 5));
    final done = await ok('device.pair', {'id': 'den_tv', 'code': code});
    expect(done['paired'], isTrue);
  }

  group('pairing by the code on screen', () {
    test('the first call shows a code, a malformed code is refused, and the '
        'right one pairs', () async {
      final started = await ok('device.pair', {'id': 'den_tv'});
      expect(started['paired'], isFalse);
      expect(started['needsCode'], isTrue);
      expect(started['message'], contains('Den TV shows a code'));
      final code = await tv.codeShown.future.timeout(
        const Duration(seconds: 5),
      );

      final bad = await fails('device.pair', {
        'id': 'den_tv',
        'code': '12',
      }, 'invalid');
      expect(bad['message'], contains('six letters and digits'));
      final notText = await fails('device.pair', {
        'id': 'den_tv',
        'code': 123456,
      }, 'invalid');
      expect(notText['message'], contains('Den TV'));

      final done = await ok('device.pair', {
        'id': 'den_tv',
        'code': ' ${code.toLowerCase()} ',
      });
      expect(done['paired'], isTrue);
      expect(done['message'], contains('Den TV is paired'));
      expect(tv.trusted, hasLength(1));
      final got = await ok('device.get', {'id': 'den_tv'});
      expect(((got['device'] as Map)['remote'] as Map)['paired'], isTrue);
    });

    test('a mistyped code says to check it, never repeats it, and the right '
        'one still pairs', () async {
      await ok('device.pair', {'id': 'den_tv'});
      final code = await tv.codeShown.future.timeout(
        const Duration(seconds: 5),
      );
      final first = int.parse(code.substring(0, 2), radix: 16);
      final wrong =
          '${((first + 1) % 256).toRadixString(16).padLeft(2, '0')}'
          '${code.substring(2)}';
      final error = await fails('device.pair', {
        'id': 'den_tv',
        'code': wrong,
      }, 'pairing_failed');
      expect(error['message'], contains('Check the code on Den TV'));
      expect(
        '${error['message']}'.toLowerCase(),
        isNot(contains(wrong.toLowerCase())),
      );
      expect(tv.trusted, isEmpty);

      await ok('device.pair', {'id': 'den_tv', 'code': code});
      expect(tv.trusted, hasLength(1));
    });

    test('finishing with no pairing started fails in words', () async {
      final error = await fails('device.pair', {
        'id': 'den_tv',
        'code': 'AB12CD',
      }, 'pairing_failed');
      expect(error['message'], isNotEmpty);
    });

    test('a TV that is not there says it could not be reached', () async {
      await tv.close();
      final error = await fails('device.pair', {'id': 'den_tv'}, 'timeout');
      expect(error['message'], contains('Den TV'));
    });

    test('remote.pair on a thing with no TV remote is refused', () async {
      await ok('device.add', {
        'id': 'desk_lamp',
        'name': 'Desk lamp',
        'driver': 'philips_wiz_udp',
        'host': '127.0.0.1',
      });
      final error = await fails('remote.pair', {'id': 'desk_lamp'}, 'invalid');
      expect(error['message'], contains('has no remote to pair'));
    });

    test('remote.pair on the TV itself takes the same two steps', () async {
      final started = await ok('remote.pair', {'id': 'den_tv'});
      expect(started['method'], 'code');
      expect(started['needsCode'], isTrue);
      final code = await tv.codeShown.future.timeout(
        const Duration(seconds: 5),
      );
      final done = await ok('remote.pair', {'id': 'den_tv', 'code': code});
      expect(done['paired'], isTrue);
    });
  });

  group('the remote of a TV paired by code', () {
    test('before pairing a key asks for the user', () async {
      await fails('remote.key', {'id': 'den_tv', 'key': 'up'}, 'needs_user');
      expect(tv.remoteSockets, isEmpty);
    });

    test('info says it takes the remote route, types any language and '
        'lists the keys', () async {
      await pair();
      final info = await ok('remote.info', {'id': 'den_tv'});
      expect(info['route'], 'remote');
      expect(info['remotePairable'], isFalse);
      expect(info['text'], isTrue);
      expect(info['anyLanguage'], isTrue);
      expect(info['apps'], isTrue);
      expect(
        info['keys'],
        containsAll(['up', 'ok', 'back', 'home', 'volume_up', 'mute']),
      );
    });

    test('keys, a long press and a key it does not know', () async {
      await pair();
      final up = await ok('remote.key', {'id': 'den_tv', 'key': 'up'});
      expect(up['route'], 'remote');
      await ok('remote.key', {
        'id': 'den_tv',
        'key': 'home',
        'longPress': true,
      });
      await ok('remote.key', {'id': 'den_tv', 'key': 'volume_up'});
      await until(() => tv.keys.length >= 4);
      expect(tv.keys, [(19, 3), (3, 1), (3, 2), (24, 3)]);

      final bad = await fails('remote.key', {
        'id': 'den_tv',
        'key': 'not_a_key',
      }, 'invalid');
      expect(bad['message'], contains('not_a_key'));
    });

    test('typing any script with Enter, and text it refuses', () async {
      await pair();
      final typed = await ok('remote.text', {
        'id': 'den_tv',
        'text': 'नमस्ते',
        'enter': true,
      });
      expect(typed['typed'], 'नमस्ते'.runes.length);
      await until(() => tv.texts.isNotEmpty && tv.keys.isNotEmpty);
      expect(tv.texts.single.$1, 'नमस्ते');
      expect(tv.keys.last.$1, 66, reason: 'Enter after the text');

      for (final bad in ['', 'a\u0007b', 'x' * 1001]) {
        await fails('remote.text', {'id': 'den_tv', 'text': bad}, 'invalid');
      }
      await fails('remote.text', {'id': 'den_tv', 'text': 42}, 'invalid');
    });

    test('state, then the app it saw is in the app list', () async {
      await pair();
      final state = await ok('remote.state', {'id': 'den_tv'});
      expect(state['power'], 'on');
      expect(state['app'], 'com.example.player');
      final apps = await ok('remote.apps', {'id': 'den_tv'});
      expect(
        (apps['apps'] as List).map((a) => (a as Map)['id']),
        contains('com.example.player'),
      );
    });

    test('launching an app or a link, and launches it refuses', () async {
      await pair();
      await ok('remote.launch', {'id': 'den_tv', 'app': 'com.example.player'});
      await ok('remote.launch', {
        'id': 'den_tv',
        'link': 'https://example.com/watch?v=1',
      });
      await until(() => tv.links.length >= 2);
      expect(tv.links, [
        'market://launch?id=com.example.player',
        'https://example.com/watch?v=1',
      ]);
      await fails('remote.launch', {'id': 'den_tv'}, 'invalid');
      await fails('remote.launch', {
        'id': 'den_tv',
        'app': 'a.b',
        'link': 'https://example.com',
      }, 'invalid');
      await fails('remote.launch', {
        'id': 'den_tv',
        'app': 'bad app; rm',
      }, 'invalid');
    });

    test(
      'inputs are the HDMI ports, and an input it has not is refused',
      () async {
        await pair();
        final inputs = await ok('remote.inputs', {'id': 'den_tv'});
        expect((inputs['inputs'] as List).map((i) => (i as Map)['id']), [
          'hdmi1',
          'hdmi2',
          'hdmi3',
          'hdmi4',
        ]);
        await ok('remote.input', {'id': 'den_tv', 'input': 'hdmi2'});
        await until(() => tv.keys.isNotEmpty);
        await fails('remote.input', {
          'id': 'den_tv',
          'input': 'hdmi9',
        }, 'invalid');
        await fails('remote.input', {
          'id': 'den_tv',
          'input': 'no spaces',
        }, 'invalid');
      },
    );

    test('power off presses power once, and power on when already on '
        'presses nothing', () async {
      await pair();
      await ok('remote.state', {'id': 'den_tv'});
      final keysBefore = tv.keys.length;
      final on = await ok('remote.power', {'id': 'den_tv', 'on': true});
      expect(on['how'], 'key');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(tv.keys.length, keysBefore);

      final off = await ok('remote.power', {'id': 'den_tv', 'on': false});
      expect(off['how'], 'key');
      await until(() => tv.keys.length > keysBefore);
      expect(tv.keys.last.$1, 26);

      await fails('remote.power', {'id': 'den_tv', 'on': 'yes'}, 'invalid');
    });

    test('a TV gone asleep with no MAC cannot be woken, and says so', () async {
      await pair();
      await tv.close();
      final off = await ok('remote.power', {'id': 'den_tv', 'on': false});
      expect(off['on'], isFalse);
      final error = await fails('remote.power', {
        'id': 'den_tv',
        'on': true,
      }, 'invalid');
      expect(error['message'], contains('MAC address'));
    });

    test(
      'a key to a TV that stopped answering is a timeout naming it',
      () async {
        await pair();
        await tv.close();
        final error = await engine.handle('remote.key', {
          'id': 'den_tv',
          'key': 'up',
        });
        expect(error['ok'], isFalse);
        expect((error['error'] as Map)['type'], 'timeout');
        expect((error['error'] as Map)['message'], contains('Den TV'));
      },
    );
  });
}
