@TestOn('mac-os || linux')
@Timeout(Duration(seconds: 90))
library;

import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// `learn.scene` and `learn.trace`, through the engine and `omni learn`.
void main() {
  late Directory home;
  final secrets = InMemorySecretStore();

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_learn_scene');
  });

  tearDown(() async {
    await home.delete(recursive: true);
  });

  Future<(int, Map<String, Object?>)> omni(List<String> args) async {
    final out = StringBuffer();
    final code = await OmniCommandRunner(
      out: out,
      input: const Stream.empty(),
      engineFactory: (h, {tap}) => OmniEngine.open(
        home: h,
        secrets: secrets,
        tap: tap,
        mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      ),
    ).run(['--home', home.path, 'learn', ...args]);
    return (code, jsonDecode(out.toString()) as Map<String, Object?>);
  }

  test('lists every scene kind with its parameters', () async {
    final (code, r) = await omni(['scene']);
    expect(code, 0);
    final kinds = [for (final k in r['kinds']! as List) (k as Map)['id']];
    expect(kinds, containsAll(['divider', 'pinout', 'mqtt', 'timing']));
  });

  test('says what one scene shows with its values', () async {
    final (code, r) = await omni(['scene', 'divider', 'r1=10k', 'r2=4k7']);
    expect(code, 0);
    final scene = r['scene']! as Map;
    expect(scene['describe'], contains('1.60 V'));
    final (bad, e) = await omni(['scene', 'dividr']);
    expect(bad, 1);
    expect('${(e['error']! as Map)['message']}', contains('no scene dividr'));
  });

  test('lists the scenes a lesson places, by section', () async {
    final (code, r) = await omni(['scene', '--lesson', 'uno-06']);
    expect(code, 0);
    final scenes = [for (final s in r['scenes']! as List) s as Map];
    expect(scenes.map((s) => s['kind']), contains('pull'));
    expect(scenes.firstWhere((s) => s['kind'] == 'pull')['section'], 'Learn');
  });

  test('checks an ESP32 lesson with no compiled program on the interpreter, '
      'and keeps the pass', () async {
    final (code, r) = await omni(['verify', 'esp32-02']);
    expect(code, 0, reason: '$r');
    expect((r['result']! as Map)['passed'], isTrue);
    final (_, shown) = await omni(['show', 'esp32-02']);
    expect((shown['progress']! as Map)['simPassed'], isNotNull);
    // An exercise with no code of the learner's runs its answer and keeps
    // nothing.
    final (_, ex) = await omni(['verify', 'esp32-02', '--exercise', '1']);
    expect((ex['result']! as Map)['passed'], isTrue);
    final (_, again) = await omni(['show', 'esp32-02']);
    expect((again['progress']! as Map)['exercises'], anyOf(isNull, isEmpty));
  });

  test('traces a lesson\'s pins from its run in the simulator', () async {
    final (code, r) = await omni([
      'trace',
      'uno-07',
      '--pins',
      'D2,D9',
      '--to',
      '3000',
    ]);
    expect(code, 0);
    final pins = {for (final p in r['pins']! as List) (p as Map)['pin']: p};
    // Two presses: the LED toggles on, then off.
    expect(pins['D9']!['rising'], 1);
    // The button pin falls on each press, with its bounce.
    expect(pins['D2']!['rising'] as int, greaterThanOrEqualTo(2));
    final (bad, e) = await omni(['trace', 'uno-07', '--pins', 'IO23']);
    expect(bad, 1);
    expect('${(e['error']! as Map)['message']}', contains('no pin IO23'));
  });

  test('zooms on an SPI byte and a window under a millisecond, in '
      'microseconds', () async {
    final (code, r) = await omni([
      'trace',
      'uno-20',
      '--pins',
      'D13,D11,D12,D10',
      '--to',
      '3500',
      '--spi',
      '2',
    ]);
    expect(code, 0, reason: '$r');
    expect(r['unit'], 'us');
    expect(r['transfer'], 2);
    final picked = [
      for (final b in r['spi']! as List)
        if ((b as Map)['picked'] == true) b,
    ].single;
    expect(picked['mosi'], 0xff);
    expect(picked['sck_pin'], 'D13');
    final (_, us) = await omni([
      'trace',
      'uno-20',
      '--pins',
      'D13',
      '--from-us',
      '0',
      '--to-us',
      '500',
    ]);
    expect(us['to_us'], 500);
    final (bad, e) = await omni([
      'trace',
      'uno-20',
      '--pins',
      'D13',
      '--from-us',
      '10',
    ]);
    expect(bad, 1);
    expect('${(e['error']! as Map)['message']}', contains('go together'));
  });

  test('gives the frames of LED colours and the GATT table of a run', () async {
    final (code, r) = await omni([
      'trace',
      'esp32_s3_c3-03',
      '--pins',
      'GPIO38',
      '--frames',
    ]);
    expect(code, 0, reason: '$r');
    final frames = r['frames']! as List;
    expect((frames.first as Map)['bytes'], [0, 40, 0]);
    final (_, ble) = await omni(['trace', 'esp32-09', '--ble']);
    expect(((ble['ble']! as Map)['name']), 'Den Button');
  });
}
