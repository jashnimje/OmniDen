import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// The engine for one test, kept open across the CLI's connect and close.
class _Shared implements EngineConnection {
  _Shared(this.engine);

  final OmniEngine engine;
  final calls = <(String, Map<String, Object?>)>[];

  @override
  Future<Map<String, Object?>> handle(
    String command,
    Map<String, Object?> args,
  ) {
    calls.add((command, args));
    return engine.handle(command, args);
  }

  @override
  Future<Stream<Map<String, Object?>>> events({bool packets = false}) async =>
      engine.events;

  @override
  Future<void> close() async {}
}

class _Runner extends OmniCommandRunner {
  _Runner(this.shared, StringSink out)
    : super(out: out, input: const Stream.empty());

  final _Shared shared;

  @override
  Future<EngineConnection> connect({PacketTap? tap}) async => shared;
}

void main() {
  late Directory home;
  late OmniEngine engine;
  late _Shared shared;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_removed_cli');
    engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    );
    shared = _Shared(engine);
    await engine.handle('device.add', {
      'id': 'lamp',
      'driver': 'philips_wiz_udp',
      'host': '127.0.0.1',
      'room': 'Study',
    });
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  Future<(int, Map<String, Object?>)> omni(List<String> args) async {
    final out = StringBuffer();
    final code = await _Runner(shared, out).run(args);
    return (code, jsonDecode(out.toString()) as Map<String, Object?>);
  }

  List<Object?> lastCall() => [shared.calls.last.$1, shared.calls.last.$2];

  test('omni removed lists every kind and puts one back', () async {
    await omni(['room', 'remove', 'study']);
    final (code, listed) = await omni(['removed', 'list']);
    expect(code, 0);
    expect(lastCall(), ['removed.list', <String, Object?>{}]);
    expect((listed['removed'] as List).single, containsPair('kind', 'room'));
    await omni(['removed', 'list', 'room']);
    expect(lastCall(), [
      'removed.list',
      {'kind': 'room'},
    ]);
    final (back, restored) = await omni([
      'removed',
      'restore',
      'room',
      'study',
    ]);
    expect(back, 0);
    expect(lastCall(), [
      'removed.restore',
      {'kind': 'room', 'id': 'study'},
    ]);
    expect(restored['devices'], ['lamp']);
  });

  test('omni board unpin and omni zone unmap send their commands', () async {
    await omni(['board', 'unpin', 'desk', 'relay']);
    expect(lastCall(), [
      'board.pin.remove',
      {'id': 'desk', 'pin': 'relay'},
    ]);
    await omni(['zone', 'unmap', 'home']);
    expect(lastCall(), [
      'zone.area.remove',
      {'id': 'home'},
    ]);
  });

  test('omni alerts device sets one device and follows the house '
      'again', () async {
    final (code, set) = await omni([
      'alerts',
      'device',
      'lamp',
      '--offline',
      'off',
      '--after',
      '30',
    ]);
    expect(code, 0);
    expect(lastCall(), [
      'alerts.device',
      {'id': 'lamp', 'offline': false, 'minutes': 30},
    ]);
    expect(set['alerts'], {'offline': false, 'minutes': 30});
    await omni(['alerts', 'device', 'lamp', '--offline', 'house']);
    expect(lastCall(), [
      'alerts.device',
      {'id': 'lamp', 'offline': null},
    ]);
  });

  test('omni favourite order puts the favourites in order', () async {
    final (code, _) = await omni(['favourite', 'order', 'lamp']);
    expect(code, 0);
    expect(lastCall(), [
      'favourite.order',
      {
        'ids': ['lamp'],
      },
    ]);
  });
}
