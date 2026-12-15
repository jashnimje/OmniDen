@TestOn('mac-os || linux')
@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart' show UsageException;
import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

/// `omni remote`: every remote action the app's TV page takes, from the
/// command line.
void main() {
  late Directory home;
  late int closedPort;
  final secrets = InMemorySecretStore();

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_remote_cli');
    final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    closedPort = closed.port;
    await closed.close();
  });

  tearDown(() => home.delete(recursive: true));

  Future<(int, Map<String, Object?>)> omni(
    List<String> args, {
    String input = '',
  }) async {
    final out = StringBuffer();
    final code = await OmniCommandRunner(
      out: out,
      input: Stream.value(utf8.encode(input)),
      engineFactory: (h, {tap}) =>
          OmniEngine.open(home: h, secrets: secrets, tap: tap),
    ).run(['--home', home.path, ...args]);
    final text = out.toString();
    final json = text.substring(text.indexOf('{'));
    return (code, jsonDecode(json) as Map<String, Object?>);
  }

  Future<void> addTv() async {
    final (code, added) = await omni([
      'call',
      'device.add',
      jsonEncode({
        'id': 'lounge_tv',
        'name': 'Lounge TV',
        'driver': 'android_tv_remote',
        'host': '127.0.0.1',
        'port': closedPort,
      }),
    ]);
    expect(code, 0, reason: '$added');
  }

  test(
    'info says the TV takes the remote and lists the keys by name',
    () async {
      await addTv();
      final (code, info) = await omni(['remote', 'lounge_tv', 'info']);
      expect(code, 0, reason: '$info');
      expect(info['kind'], 'androidTv');
      expect(info['route'], 'remote');
      expect(
        info['keys'],
        containsAll(['up', 'ok', 'back', 'home', 'menu', 'volume_up', 'mute']),
      );
    },
  );

  test(
    'keys, typing, apps, inputs, power and state reach the remote',
    () async {
      await addTv();
      for (final args in [
        ['key', 'home', '--long'],
        ['text', 'stranger', 'things', '--enter'],
        ['launch', 'com.netflix.ninja'],
        ['link', 'https://example.com/watch'],
        ['input', 'hdmi2'],
        ['state'],
      ]) {
        final (code, r) = await omni(['remote', 'lounge_tv', ...args]);
        // Not paired yet, so the TV is never reached: the user pairs first.
        expect(code, 1, reason: '$args $r');
        expect((r['error'] as Map)['type'], 'needs_user', reason: '$args');
      }
      final (code, apps) = await omni(['remote', 'lounge_tv', 'apps']);
      expect(code, 0, reason: '$apps');
      expect(apps['apps'], isEmpty);
      final (_, inputs) = await omni(['remote', 'lounge_tv', 'inputs']);
      expect(inputs['inputs'], hasLength(4));
    },
  );

  test('adb is for a TV paired with its code, and a closed port says to turn '
      'network debugging on', () async {
    await addTv();
    final (code, r) = await omni([
      'remote',
      'lounge_tv',
      'adb',
      '--port',
      '$closedPort',
    ]);
    expect(code, 1);
    expect((r['error'] as Map)['message'], contains('network debugging'));
  });

  test('bad words are a usage error, not a command', () async {
    await addTv();
    for (final args in [
      ['power', 'sideways'],
      ['key'],
      ['key', 'home', '--repeat'],
      ['text'],
      ['adb', '--port'],
      ['pair', 'ABC123'],
      ['shout'],
    ]) {
      await expectLater(
        omni(['remote', 'lounge_tv', ...args]),
        throwsA(isA<UsageException>()),
        reason: '$args',
      );
    }
  });
}
