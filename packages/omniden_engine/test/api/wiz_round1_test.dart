import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/devices/wiz_pilot.dart';
import 'package:test/test.dart';

import '../support/fake_wiz_bulb.dart';

const _key = '00112233445566778899aabbccddeeff';
const _otherKey = 'ffeeddccbbaa99887766554433221100';

/// A light bulb's paths through the engine that the other tests leave out:
/// a bulb that never answers, a home key that is the wrong one, and the
/// words each bulb error becomes.
void main() {
  late Directory home;
  late InMemorySecretStore secrets;
  late OmniEngine engine;
  final bulbs = <FakeWizBulb>[];
  final silent = <RawDatagramSocket>[];

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_wiz_round1');
    secrets = InMemorySecretStore();
    engine = await OmniEngine.open(home: home, secrets: secrets);
  });
  tearDown(() async {
    await engine.close();
    for (final b in bulbs) {
      b.close();
    }
    bulbs.clear();
    for (final s in silent) {
      s.close();
    }
    silent.clear();
    await home.delete(recursive: true);
  });

  Future<Map<String, Object?>> add(String id, String host, int port) async {
    final added = await engine.handle('device.add', {
      'id': id,
      'name': 'Hall lamp',
      'driver': 'philips_wiz_udp',
      'host': host,
      'port': port,
    });
    expect(added['ok'], isTrue, reason: '$added');
    return added;
  }

  Future<Map<String, Object?>> power(bool on) =>
      engine.handle('device.invoke', {
        'id': 'hall',
        'capability': 'power',
        'params': {'value': on},
      });

  test('a bulb that never answers is a timeout, with no class name in '
      'the words', () async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    silent.add(socket);
    var heard = 0;
    socket.listen((e) {
      if (e == RawSocketEvent.read && socket.receive() != null) heard++;
    });
    await add('hall', socket.address.address, socket.port);
    final reply = await power(true);
    expect(reply['ok'], isFalse);
    final error = reply['error'] as Map;
    expect(error['type'], 'timeout');
    expect('${error['message']}', isNot(contains('Exception')));
    expect(heard, greaterThan(0), reason: 'the command did go out');
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('a home key that is the wrong one is refused as a rejected key, and '
      'the right one then works', () async {
    final b = await FakeWizBulb.start(
      module: 'ESP25_SHRGB_01',
      range: const [2200, 6500],
      key: _key,
    );
    bulbs.add(b);
    await add('hall', b.host, b.port);
    final stored = await engine.handle('secret.set', {
      'deviceId': 'hall',
      'key': 'signingKey',
      'value': _otherKey,
    });
    expect(stored['ok'], isTrue, reason: '$stored');
    final refused = await power(true);
    expect((refused['error'] as Map)['type'], 'secret_rejected');
    expect(
      '${(refused['error'] as Map)['message']}',
      isNot(contains(_otherKey)),
      reason: 'a key is never repeated back',
    );
    expect(b.pilot['state'], false);

    await engine.handle('secret.set', {
      'deviceId': 'hall',
      'key': 'signingKey',
      'value': _key,
    });
    final on = await power(true);
    expect(on['ok'], isTrue, reason: '$on');
    expect(b.pilot['state'], true);
  });

  group('the words a bulb error becomes', () {
    const bulb = WizBulb(kind: 'white', minK: 2700, maxK: 6500);

    CommandFailedException words(
      Object? error,
      Map<String, Object?> sent, {
      bool signed = false,
      bool pro = false,
      WizBulb? on = bulb,
    }) => wizErrorOf(error, sent, on, 'Hall lamp', signed: signed, pro: pro);

    test('a white the bulb does not do names its range', () {
      final e = words(
        {'code': -32602, 'message': 'Invalid params'},
        {
          'method': 'setPilot',
          'params': {'temp': 9000},
        },
      );
      expect(e.message, contains('does not do 9000 K'));
      expect(e.message, contains(bulb.rangeWords!));
    });

    test('other refused values say what a bulb takes', () {
      final e = words(
        {'code': -32602, 'message': 'Invalid params'},
        {
          'method': 'setPilot',
          'params': {'dimming': 3},
        },
      );
      expect(e.message, startsWith('Hall lamp did not take'));
      expect(e.message, contains('10 to 100 %'));
    });

    test('a method it does not know points at its firmware', () {
      final e = words(
        {'code': -32601, 'message': 'Method not found'},
        {'method': 'setFancy'},
      );
      expect(e.message, contains('does not know setFancy'));
      expect(e.message, contains('firmware'));
    });

    test('an unsigned write to a bulb that wants the key asks for it', () {
      final e = words(
        {'code': -32602},
        {'method': 'setPilot', 'params': <String, Object?>{}},
        pro: true,
      );
      expect(e, isA<SecretNeededException>());
    });

    test('a wrong signature is a rejected key', () {
      final e = words(
        {'code': -32605, 'message': 'Security error'},
        {'method': 'setPilot', 'params': <String, Object?>{}},
        signed: true,
        pro: true,
      );
      expect(e, isA<SecretRejectedException>());
    });

    test('any other error keeps its code and message', () {
      final e = words(
        {'code': -1, 'message': 'busy'},
        {'method': 'setPilot'},
        on: null,
      );
      expect(e.message, 'Hall lamp replied with an error -1: busy');
      expect(
        words('odd', {'method': 'getPilot'}, on: null).message,
        'Hall lamp replied with an error: odd',
      );
    });
  });

  group('the JSON a bulb is sent', () {
    test('control characters and quotes are escaped as the bulb expects', () {
      expect(wizJson('a"b\\c\n\r\t\b\f'), r'"a\"b\\c\n\r\t\b\f"');
      expect(wizJson('\u0001'), r'"\u0001"');
    });

    test('whole floats keep a decimal point, and odd values are refused', () {
      expect(wizJson(2.0), '2.0');
      expect(
        wizJson({
          'r': 1,
          'on': true,
          'l': [null],
        }),
        '{"r":1,"on":true,"l":[null]}',
      );
      expect(() => wizJson(double.nan), throwsArgumentError);
      expect(() => wizJson(Object()), throwsArgumentError);
    });
  });
}
