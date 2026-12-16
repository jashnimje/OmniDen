@TestOn('mac-os || linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../support/fake_wiz_bulb.dart';

Map<String, Object?> edge(String from, String to) => {
  'id': '$from-$to',
  'from': {'node': from, 'port': 'out'},
  'to': {'node': to, 'port': 'in'},
};

Map<String, Object?> brightness(String id, int value) => {
  'id': id,
  'type': 'device_capability',
  'config': {
    'deviceId': 'desk_lamp',
    'capabilityId': 'brightness',
    'params': {'value': value},
  },
};

/// Dims the lamp, waits ten minutes, then brightens it.
final dimThenBright = <String, Object?>{
  'schemaVersion': 1,
  'id': 'dim_then_bright',
  'name': 'Dim then bright',
  'nodes': [
    {'id': 'go', 'type': 'manual'},
    brightness('dim', 40),
    {
      'id': 'wait',
      'type': 'delay',
      'config': {'ms': 600000},
    },
    brightness('bright', 90),
  ],
  'edges': [edge('go', 'dim'), edge('dim', 'wait'), edge('wait', 'bright')],
};

/// Runs every second once the engine runs automations on its own.
final ticker = <String, Object?>{
  'schemaVersion': 1,
  'id': 'ticker',
  'name': 'Ticker',
  'nodes': [
    {
      'id': 'every',
      'type': 'interval',
      'config': {'seconds': 1},
    },
    {
      'id': 'say',
      'type': 'notify',
      'config': {'title': 'tick'},
    },
  ],
  'edges': [edge('every', 'say')],
};

/// A WiZ bulb on loopback that answers every request after [delay].
class _SlowBulb {
  _SlowBulb._(this._udp, this.delay) {
    _udp.incoming.listen((d) async {
      final m = jsonDecode(d.text) as Map;
      final params = m['params'];
      if (m['method'] == 'setPilot' && params is Map) {
        dimmings.add(params['dimming'] as int?);
      }
      await Future<void>.delayed(delay);
      final result = m['method'] == 'getPilot'
          ? {'state': true, 'dimming': dimmings.lastOrNull ?? 100}
          : {'success': true};
      try {
        _udp.send(
          d.address,
          d.port,
          utf8.encode(jsonEncode({'method': m['method'], 'result': result})),
        );
      } on SocketException {
        // Closed with the test.
      }
    });
  }

  static Future<_SlowBulb> start(Duration delay) async =>
      _SlowBulb._(await UdpTransport.bind(), delay);

  final UdpTransport _udp;
  final Duration delay;
  final dimmings = <int?>[];

  int get port => _udp.localPort;

  void close() => _udp.close();
}

/// Waits until [done] holds, failing after [within].
Future<void> until(
  FutureOr<bool> Function() done, {
  Duration within = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(within);
  while (!await done()) {
    if (DateTime.now().isAfter(deadline)) fail('timed out waiting');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late Directory home;
  late InMemorySecretStore secrets;
  late FakeWizBulb bulb;
  OmniEngine? engine;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_restart');
    secrets = InMemorySecretStore();
    bulb = await FakeWizBulb.start(
      module: 'ESP56_SHTW3_01',
      range: [2200, 6500],
    );
  });

  tearDown(() async {
    await engine?.close();
    engine = null;
    bulb.close();
    await home.delete(recursive: true);
  });

  Future<Map<String, Object?>> ok(
    OmniEngine e,
    String command,
    Map<String, Object?> args,
  ) async {
    final result = await e.handle(command, args);
    expect(result['ok'], isTrue, reason: '$command: $result');
    return result;
  }

  List<int?> dimmings() => [
    for (final r in bulb.requests)
      if (r['method'] == 'setPilot') (r['params'] as Map)['dimming'] as int?,
  ];

  test('an engine closed in the middle of a run reopens with the run '
      'cancelled, the first step kept, the rest never sent, and its timers '
      'armed again', () async {
    final first = engine = await OmniEngine.open(home: home, secrets: secrets);
    await ok(first, 'device.add', {
      'id': 'desk_lamp',
      'name': 'Desk lamp',
      'driver': 'philips_wiz_udp',
      'host': bulb.host,
      'port': bulb.port,
    });
    await ok(first, 'flow.save', {'flow': dimThenBright});
    await ok(first, 'flow.save', {'flow': ticker});

    final run = first.handle('flow.run', {'id': 'dim_then_bright'});
    await until(() => dimmings().contains(40));

    final watch = Stopwatch()..start();
    await first.close();
    engine = null;
    expect(
      watch.elapsed,
      lessThan(const Duration(seconds: 5)),
      reason: 'close does not wait out the ten minute delay',
    );
    final ran = await run.timeout(const Duration(seconds: 5));
    final traces = (ran['runs'] as List?) ?? const [];
    expect(traces.map((t) => (t as Map)['outcome']), everyElement('cancelled'));

    final second = engine = await OmniEngine.open(home: home, secrets: secrets);
    final device =
        (await ok(second, 'device.get', {'id': 'desk_lamp'}))['device'] as Map;
    expect((device['state'] as Map)['dimming'], 40);

    final log =
        (await ok(second, 'flow.log', {'id': 'dim_then_bright'}))['runs']
            as List;
    expect(log, hasLength(1));
    expect((log.single as Map)['outcome'], 'cancelled');

    expect(
      second.flows.loadedFlows,
      containsAll(['dim_then_bright', 'ticker']),
    );
    second.flows.startTimers();
    await until(() async {
      final runs =
          (await ok(second, 'flow.log', {'id': 'ticker'}))['runs'] as List;
      return runs.isNotEmpty;
    });
    expect(dimmings(), [40], reason: 'the step after the delay never ran');
  });

  test('a command the device is answering when the engine closes is saved, '
      'and the ones queued behind it are refused, never sent', () async {
    final slow = await _SlowBulb.start(const Duration(milliseconds: 200));
    addTearDown(slow.close);
    final first = engine = await OmniEngine.open(home: home, secrets: secrets);
    await ok(first, 'device.add', {
      'id': 'desk_lamp',
      'name': 'Desk lamp',
      'driver': 'philips_wiz_udp',
      'host': '127.0.0.1',
      'port': slow.port,
    });
    final sentBefore = slow.dimmings.length;
    final pending = [
      for (var v = 30; v <= 50; v += 10)
        first.handle('device.invoke', {
          'id': 'desk_lamp',
          'capability': 'brightness',
          'params': {'value': v},
        }),
    ];
    await until(() => slow.dimmings.length > sentBefore);
    await first.close();
    engine = null;
    final results = await Future.wait(pending);
    expect(results.first['ok'], isTrue, reason: '${results.first}');
    for (final r in results.skip(1)) {
      expect(r['ok'], isFalse);
      expect((r['error'] as Map)['type'], 'not_ready', reason: '$r');
    }
    expect(slow.dimmings.skip(sentBefore), [30]);

    final second = engine = await OmniEngine.open(home: home, secrets: secrets);
    final device =
        (await ok(second, 'device.get', {'id': 'desk_lamp'}))['device'] as Map;
    expect(
      (device['state'] as Map)['dimming'],
      30,
      reason: 'the store agrees with what the bulb took',
    );
    await ok(second, 'device.invoke', {
      'id': 'desk_lamp',
      'capability': 'brightness',
      'params': {'value': 75},
    });
    expect(slow.dimmings.last, 75);
  });

  test('a run started by hand whose step is still out when the engine '
      'closes has its run log written before the database closes', () async {
    // The step's reply comes after close has started, so the run ends, and
    // writes its log, late in the close.
    final slow = await _SlowBulb.start(const Duration(milliseconds: 300));
    addTearDown(slow.close);
    final first = engine = await OmniEngine.open(home: home, secrets: secrets);
    await ok(first, 'device.add', {
      'id': 'desk_lamp',
      'name': 'Desk lamp',
      'driver': 'philips_wiz_udp',
      'host': '127.0.0.1',
      'port': slow.port,
    });
    await ok(first, 'flow.save', {'flow': dimThenBright});
    final sentBefore = slow.dimmings.length;
    final run = first.handle('flow.run', {'id': 'dim_then_bright'});
    await until(() => slow.dimmings.length > sentBefore);
    // The automations close first: by then the run they cancelled has
    // ended and its log is written, while the database is still open.
    await first.flows.close();
    final logged =
        (await ok(first, 'flow.log', {'id': 'dim_then_bright'}))['runs']
            as List;
    expect(logged, hasLength(1), reason: 'flows.close waited for the run');
    await first.close();
    engine = null;
    await run.timeout(const Duration(seconds: 5));

    final second = engine = await OmniEngine.open(home: home, secrets: secrets);
    final log =
        (await ok(second, 'flow.log', {'id': 'dim_then_bright'}))['runs']
            as List;
    expect(log, hasLength(1), reason: 'the run log was written');
    expect((log.single as Map)['outcome'], 'cancelled');
    final device =
        (await ok(second, 'device.get', {'id': 'desk_lamp'}))['device'] as Map;
    expect((device['state'] as Map)['dimming'], 40);
  });
}
