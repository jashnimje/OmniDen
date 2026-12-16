import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

/// Records every request and replays scripted outcomes.
class FakeChannel implements DriverChannel {
  final requests = <ChannelRequest>[];
  final outcomes = <FutureOr<ChannelReply> Function(ChannelRequest)>[];

  @override
  Future<ChannelReply> send(ChannelRequest request) async {
    requests.add(request);
    if (outcomes.isEmpty) return const ChannelReply({'result': 'ok'});
    return outcomes.removeAt(0)(request);
  }
}

Device lamp({
  String host = '10.0.0.5',
  int? port,
  String? stableId = 'a8bb50aabbcc',
}) => Device(
  id: 'desk_lamp',
  name: 'Desk lamp',
  driverId: 'philips_wiz_udp',
  host: host,
  port: port,
  stableId: stableId,
  state: const {'state': true, 'dimming': 30, 'temp': 2700},
);

void main() {
  late InMemoryDeviceStore store;
  late FakeChannel channel;
  final now = DateTime.utc(2026, 11, 6, 18, 30);

  DeviceService service({DeviceLocator? locator}) => DeviceService(
    registry: DriverRegistry.withBuiltIns(),
    store: store,
    channels: {TransportType.udp: channel},
    locator: locator,
    clock: () => now,
  );

  setUp(() {
    store = InMemoryDeviceStore();
    channel = FakeChannel();
  });

  test('invoke validates, sends, and writes optimistic state', () async {
    await store.put(lamp());
    final result = await service().invoke('desk_lamp', 'brightness', {
      'value': 80,
    });
    expect(channel.requests.single.context.params, {'value': 80});
    expect(result.device.state['dimming'], 80);
    expect(result.device.lastSeen, now);
    expect((await store.get('desk_lamp'))!.state['dimming'], 80);
  });

  test('invalid params never reach the channel', () async {
    await store.put(lamp());
    await expectLater(
      service().invoke('desk_lamp', 'brightness', {'value': 'dim'}),
      throwsA(isA<ValidationException>()),
    );
    expect(channel.requests, isEmpty);
  });

  test('unknown device, driver and capability are reported', () async {
    await store.put(lamp());
    await store.put(
      const Device(id: 'ghost', name: 'g', driverId: 'nope', host: 'x'),
    );
    final s = service();
    await expectLater(
      s.invoke('missing', 'power', {'value': true}),
      throwsA(isA<DeviceNotFoundException>()),
    );
    await expectLater(
      s.invoke('ghost', 'power', {'value': true}),
      throwsA(isA<DeviceNotFoundException>()),
    );
    await expectLater(
      s.invoke('desk_lamp', 'fly', {}),
      throwsA(isA<DeviceNotFoundException>()),
    );
  });

  test('commands to one device run one at a time, in order', () async {
    await store.put(lamp());
    final gate = Completer<void>();
    final order = <String>[];
    channel.outcomes.add((r) async {
      order.add('start ${r.context.params['value']}');
      await gate.future;
      order.add('end ${r.context.params['value']}');
      return const ChannelReply({});
    });
    channel.outcomes.add((r) {
      order.add('start ${r.context.params['value']}');
      order.add('end ${r.context.params['value']}');
      return const ChannelReply({});
    });
    final s = service();
    final first = s.invoke('desk_lamp', 'brightness', {'value': 40});
    final second = s.invoke('desk_lamp', 'brightness', {'value': 60});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(order, ['start 40']);
    gate.complete();
    await Future.wait([first, second]);
    expect(order, ['start 40', 'end 40', 'start 60', 'end 60']);
    expect((await store.get('desk_lamp'))!.state['dimming'], 60);
  });

  test('a failed command does not block the next one', () async {
    await store.put(lamp());
    channel.outcomes.add((_) => throw CommandFailedException('boom'));
    final s = service();
    await expectLater(
      s.invoke('desk_lamp', 'power', {'value': false}),
      throwsA(isA<CommandFailedException>()),
    );
    final ok = await s.invoke('desk_lamp', 'power', {'value': false});
    expect(ok.device.state['state'], false);
  });

  group('address healing', () {
    test('a timeout looks the device up by stable id and retries at the new address', () async {
      await store.put(lamp());
      channel.outcomes.add((_) => throw TransportTimeoutException('no reply'));
      String? askedFor;
      final s = service(
        locator: (driver, stableId) async {
          askedFor = stableId;
          return '10.0.0.77';
        },
      );
      final result = await s.invoke('desk_lamp', 'power', {'value': true});
      expect(askedFor, 'a8bb50aabbcc');
      expect(channel.requests.map((r) => r.device.host), [
        '10.0.0.5',
        '10.0.0.77',
      ]);
      expect(result.device.host, '10.0.0.77');
      expect((await store.get('desk_lamp'))!.host, '10.0.0.77');
    });

    test('without a stable id, or when the address did not change, the timeout stands', () async {
      await store.put(lamp(stableId: null));
      channel.outcomes.add((_) => throw TransportTimeoutException('no reply'));
      await expectLater(
        service(locator: (_, _) async => '10.0.0.77')
            .invoke('desk_lamp', 'power', {'value': true}),
        throwsA(isA<TransportTimeoutException>()),
      );
      await store.put(lamp());
      channel.outcomes.add((_) => throw TransportTimeoutException('no reply'));
      await expectLater(
        service(locator: (_, _) async => '10.0.0.5')
            .invoke('desk_lamp', 'power', {'value': true}),
        throwsA(isA<TransportTimeoutException>()),
      );
    });

    test(
      'a device that sends secrets does not follow an announced id',
      () async {
        final http = FakeChannel();
        await store.put(
          const Device(
            id: 'ha_lamp',
            name: 'HA lamp',
            driverId: 'home_assistant_entity',
            host: '192.168.1.20',
            stableId: 'ha-uuid-1',
            settings: {'entityId': 'light.desk'},
          ),
        );
        http.outcomes.add((_) => throw TransportTimeoutException('no reply'));
        final s = DeviceService(
          registry: DriverRegistry.withBuiltIns(),
          store: store,
          channels: {TransportType.http: http},
          locator: (_, _) async => '192.168.1.66',
        );
        await expectLater(
          s.refreshState('ha_lamp'),
          throwsA(
            isA<TransportTimeoutException>().having(
              (e) => e.message,
              'message',
              allOf(contains('192.168.1.66'), contains('add ha_lamp again')),
            ),
          ),
        );
        expect(http.requests.map((r) => r.device.host), ['192.168.1.20']);
        expect((await store.get('ha_lamp'))!.host, '192.168.1.20');
      },
    );

    test(
      'a Tuya device still heals, since its key never goes on the wire',
      () async {
        final tuya = FakeChannel();
        await store.put(
          const Device(
            id: 'plug',
            name: 'Plug',
            driverId: 'tuya_plug',
            host: '192.168.1.40',
            stableId: 'bf0123456789abcdefgh',
            settings: {'devId': 'bf0123456789abcdefgh'},
          ),
        );
        tuya.outcomes.add((_) => throw TransportTimeoutException('no reply'));
        final s = DeviceService(
          registry: DriverRegistry.withBuiltIns(),
          store: store,
          channels: {TransportType.tuya: tuya},
          locator: (_, _) async => '192.168.1.41',
        );
        await s.invoke('plug', 'power', {'value': true});
        expect(tuya.requests.map((r) => r.device.host), [
          '192.168.1.40',
          '192.168.1.41',
        ]);
      },
    );
  });

  test('refreshState replaces state with the polled object', () async {
    await store.put(lamp());
    channel.outcomes.add(
      (_) => const ChannelReply({
        'method': 'getPilot',
        'result': {'state': false, 'dimming': 55, 'temp': 4000},
      }),
    );
    final device = await service().refreshState('desk_lamp');
    expect(device.state, {'state': false, 'dimming': 55, 'temp': 4000});
  });

  test(
    'a polled reply with none of the state keys leaves state alone',
    () async {
      await store.put(lamp());
      channel.outcomes.add(
        (_) => const ChannelReply({
          'method': 'setPilot',
          'result': {'success': true},
        }),
      );
      final device = await service().refreshState('desk_lamp');
      expect(device.state, {'state': true, 'dimming': 30, 'temp': 2700});
      expect((await store.get('desk_lamp'))!.state, device.state);
    },
  );

  test('polls that fire faster than a device answers do not pile up '
      'ahead of commands', () async {
    await store.put(lamp());
    final gate = Completer<void>();
    var polls = 0;
    channel.outcomes.add((_) async {
      polls++;
      await gate.future;
      throw TransportTimeoutException('no reply');
    });
    for (var i = 0; i < 4; i++) {
      channel.outcomes.add((r) {
        if (r.command case {'method': 'getPilot'}) polls++;
        return const ChannelReply({
          'method': 'getPilot',
          'result': {'state': true, 'dimming': 70},
        });
      });
    }
    final s = service();
    final first = s.refreshState('desk_lamp', allowPairing: false);
    await Future<void>.delayed(Duration.zero);
    // Four more ticks of a poll timer while the first read is still out.
    final later = [
      for (var i = 0; i < 4; i++)
        s.refreshState('desk_lamp', allowPairing: false),
    ];
    final command = s.invoke('desk_lamp', 'brightness', {'value': 20});
    gate.complete();
    await expectLater(first, throwsA(isA<TransportTimeoutException>()));
    final refreshed = await Future.wait(later);
    expect(refreshed.map((d) => d.state['dimming']).toSet(), {70});
    await command;
    expect(polls, 2, reason: 'the waiting ticks share one read');
    expect((await store.get('desk_lamp'))!.state['dimming'], 20);
  });

  test('a push that lands while a poll is out is applied after it, so the '
      'newer value stays', () async {
    await store.put(lamp());
    final gate = Completer<void>();
    channel.outcomes.add((_) async {
      await gate.future;
      return const ChannelReply({
        'method': 'getPilot',
        'result': {'state': true, 'dimming': 55, 'temp': 2700},
      });
    });
    final s = service();
    final poll = s.refreshState('desk_lamp');
    await Future<void>.delayed(Duration.zero);
    final push = s.applyPush('desk_lamp', {
      'method': 'syncPilot',
      'params': {'mac': 'a8bb50aabbcc', 'state': true, 'dimming': 70},
    });
    gate.complete();
    expect((await poll).state['dimming'], 55);
    expect((await push)!.state['dimming'], 70);
    expect((await store.get('desk_lamp'))!.state['dimming'], 70);
  });

  test('a failed command leaves the stored state and last seen time as they '
      'were', () async {
    final seen = DateTime.utc(2026, 11, 6, 9);
    await store.put(lamp().copyWith(lastSeen: seen));
    channel.outcomes.add((_) => throw TransportTimeoutException('no reply'));
    final s = service();
    final events = <DeviceStateChanged>[];
    s.events.listen(events.add);
    await expectLater(
      s.invoke('desk_lamp', 'brightness', {'value': 90}),
      throwsA(isA<TransportTimeoutException>()),
    );
    final stored = (await store.get('desk_lamp'))!;
    expect(stored.state['dimming'], 30);
    expect(stored.lastSeen, seen);
    await Future<void>.delayed(Duration.zero);
    expect(events, isEmpty);
  });

  test('close lets the running command save and refuses the queued ones '
      'before they reach the device', () async {
    await store.put(lamp());
    final gate = Completer<void>();
    channel.outcomes.add((_) async {
      await gate.future;
      return const ChannelReply({});
    });
    final s = service();
    final running = s.invoke('desk_lamp', 'brightness', {'value': 45});
    await Future<void>.delayed(Duration.zero);
    final queued = s.invoke('desk_lamp', 'brightness', {'value': 85});
    final queuedFailure = expectLater(queued, throwsA(isA<StateError>()));
    final closed = s.close();
    gate.complete();
    await closed;
    expect((await running).device.state['dimming'], 45);
    await queuedFailure;
    expect(channel.requests, hasLength(1));
    expect((await store.get('desk_lamp'))!.state['dimming'], 45);
  });

  test('a refresh after a failed one reads the device again', () async {
    await store.put(lamp());
    channel.outcomes.add((_) => throw TransportTimeoutException('no reply'));
    channel.outcomes.add(
      (_) => const ChannelReply({
        'method': 'getPilot',
        'result': {'state': false, 'dimming': 10},
      }),
    );
    final s = service();
    await expectLater(
      s.refreshState('desk_lamp'),
      throwsA(isA<TransportTimeoutException>()),
    );
    expect((await store.get('desk_lamp'))!.state['dimming'], 30);
    final device = await s.refreshState('desk_lamp');
    expect(device.state['dimming'], 10);
    expect(channel.requests, hasLength(2));
  });

  group('removeDevice', () {
    test('during a slow command, the device stays gone', () async {
      await store.put(lamp());
      final gate = Completer<void>();
      channel.outcomes.add((_) async {
        await gate.future;
        return const ChannelReply({});
      });
      final s = service();
      final events = <DeviceStateChanged>[];
      s.events.listen(events.add);
      final slow = s.invoke('desk_lamp', 'brightness', {'value': 40});
      final queued = s.invoke('desk_lamp', 'brightness', {'value': 60});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await s.removeDevice('desk_lamp'), isTrue);
      gate.complete();
      await slow;
      await expectLater(queued, throwsA(isA<DeviceNotFoundException>()));
      expect(await store.get('desk_lamp'), isNull);
      expect(await s.device('desk_lamp'), isNull);
      expect(events, isEmpty);
      expect(channel.requests, hasLength(1));
    });

    test('a device added again under the same id works', () async {
      await store.put(lamp());
      final s = service();
      await s.removeDevice('desk_lamp');
      await store.put(lamp());
      final result = await s.invoke('desk_lamp', 'power', {'value': false});
      expect(result.device.state['state'], false);
      expect((await store.get('desk_lamp'))!.state['state'], false);
    });
  });

  test('two toggles at once flip the state twice', () async {
    await store.put(lamp());
    final s = service();
    final results = await Future.wait([
      s.toggle('desk_lamp', 'power'),
      s.toggle('desk_lamp', 'power'),
    ]);
    expect(channel.requests.map((r) => r.context.params['value']), [
      false,
      true,
    ]);
    expect(results.last.device.state['state'], true);
    expect((await store.get('desk_lamp'))!.state['state'], true);
    await expectLater(
      s.toggle('desk_lamp', 'rgb'),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('a healed address is saved and reported', () async {
    await store.put(lamp());
    channel.outcomes.add((_) => throw TransportTimeoutException('no reply'));
    final s = service(locator: (_, _) async => '10.0.0.77');
    final events = <DeviceStateChanged>[];
    s.events.listen(events.add);
    await s.sendCommand('desk_lamp', const {'method': 'getPilot'});
    await Future<void>.delayed(Duration.zero);
    expect(events.single.device.host, '10.0.0.77');
    expect((await store.get('desk_lamp'))!.host, '10.0.0.77');
  });

  test('an exec device is never moved by discovery', () async {
    final exec = FakeChannel();
    await store.put(
      const Device(
        id: 'pi',
        name: 'Pi',
        driverId: 'linux_host',
        host: '192.168.1.30',
        stableId: 'pi-mac',
        settings: {'username': 'pi'},
      ),
    );
    exec.outcomes.add((_) => throw TransportTimeoutException('no reply'));
    var asked = false;
    final s = DeviceService(
      registry: DriverRegistry.withBuiltIns(),
      store: store,
      channels: {TransportType.exec: exec},
      locator: (_, _) async {
        asked = true;
        return '203.0.113.9';
      },
    );
    await expectLater(
      s.invoke('pi', 'suspend', const {}),
      throwsA(isA<TransportTimeoutException>()),
    );
    expect(asked, isFalse);
    expect((await store.get('pi'))!.host, '192.168.1.30');
  });

  test(
    'a late reply to an earlier command is not taken as the poll reply',
    () async {
      const late = Duration(milliseconds: 700);
      final bulb = await UdpTransport.bind();
      var closed = false;
      bulb.incoming.listen((d) {
        final request = jsonDecode(d.text) as Map;
        final method = request['method'];
        Timer(late, () {
          if (closed) return;
          bulb.send(
            d.address,
            d.port,
            utf8.encode(
              jsonEncode({
                'method': method,
                'env': 'pro',
                'result': method == 'getPilot'
                    ? {'state': false, 'dimming': 55, 'temp': 4000}
                    : {'success': true},
              }),
            ),
          );
        });
      });
      final udp = await UdpTransport.bind();
      addTearDown(() {
        closed = true;
        bulb.close();
        udp.close();
      });
      await store.put(
        lamp(host: InternetAddress.loopbackIPv4.address, port: bulb.localPort),
      );
      final s = DeviceService(
        registry: DriverRegistry.withBuiltIns(),
        store: store,
        channels: {TransportType.udp: UdpJsonChannel(udp)},
      );
      await s.invoke('desk_lamp', 'brightness', {'value': 80});
      final polled = await s.refreshState('desk_lamp');
      expect(polled.state, {'state': false, 'dimming': 55, 'temp': 4000});
    },
  );

  test('applyPush merges syncPilot and ignores other methods', () async {
    await store.put(lamp());
    final s = service();
    final events = <DeviceStateChanged>[];
    s.events.listen(events.add);
    expect(
      await s.applyPush('desk_lamp', {'method': 'firstBeat', 'params': {}}),
      isNull,
    );
    final pushed = await s.applyPush('desk_lamp', {
      'method': 'syncPilot',
      'params': {'dimming': 90, 'temp': 3000},
    });
    expect(pushed!.state, {'state': true, 'dimming': 90, 'temp': 3000});
    await Future<void>.delayed(Duration.zero);
    expect(events.single.device.state['dimming'], 90);
  });

  test('end to end over loopback UDP with an emulated WiZ bulb', () async {
    final bulb = await UdpTransport.bind();
    final received = <Map>[];
    bulb.incoming.listen((d) {
      final request = jsonDecode(d.text) as Map;
      received.add(request);
      bulb.send(
        d.address,
        d.port,
        utf8.encode(
          jsonEncode({
            'method': request['method'],
            'env': 'pro',
            'result': {'success': true},
          }),
        ),
      );
    });
    final udp = await UdpTransport.bind();
    addTearDown(() {
      bulb.close();
      udp.close();
    });
    await store.put(
      lamp(host: InternetAddress.loopbackIPv4.address, port: bulb.localPort),
    );
    final s = DeviceService(
      registry: DriverRegistry.withBuiltIns(),
      store: store,
      channels: {TransportType.udp: UdpJsonChannel(udp)},
    );
    final result = await s.invoke('desk_lamp', 'color_temp', {
      'value': 3000,
      'brightness': 80,
    });
    expect(received.single, {
      'id': 1,
      'method': 'setPilot',
      'params': {'state': true, 'temp': 3000, 'dimming': 80},
    });
    expect(result.reply.json!['result'], {'success': true});
    expect(result.device.state['temp'], 3000);
  });

  test('stateKeyOf reads top-level keys only', () {
    expect(stateKeyOf(r'$.dimming'), 'dimming');
    expect(stateKeyOf(r"$['1']"), '1');
    expect(stateKeyOf(r'$.a.b'), isNull);
    expect(stateKeyOf(null), isNull);
  });

  test('a manifest with an invalid JSONPath is rejected at load time', () {
    expect(
      () => DriverManifest.parse({
        'schemaVersion': 1,
        'id': 'bad_path',
        'name': 'Bad',
        'category': 'misc',
        'transport': {'type': 'udp', 'port': 1},
        'statePush': {'jsonPath': r'$..[['},
        'capabilities': [
          {'id': 't', 'type': 'sensor', 'stateJsonPath': 'not a path'},
        ],
      }),
      throwsA(
        isA<ValidationException>().having((e) => e.issues.length, 'issues', 2),
      ),
    );
  });
}
