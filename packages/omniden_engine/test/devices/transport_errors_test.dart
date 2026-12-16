@TestOn('mac-os || linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/error_of.dart';
import 'package:test/test.dart';

/// Every way a transport fails ends as a typed [ApiError] in bounded time,
/// and the device queue keeps working after it.
void main() {
  late InMemoryDeviceStore store;
  late DriverRegistry registry;
  late UdpTransport udp;
  final secrets = InMemorySecretStore();

  setUp(() async {
    store = InMemoryDeviceStore();
    registry = DriverRegistry.withBuiltIns();
    udp = await UdpTransport.bind();
  });

  tearDown(() => udp.close());

  DeviceService service({DeviceLocator? locator}) => DeviceService(
    registry: registry,
    store: store,
    locator: locator,
    channels: {
      TransportType.udp: UdpJsonChannel(udp),
      TransportType.http: HttpChannel(secrets: secrets),
      TransportType.tuya: TuyaChannel(secrets),
      TransportType.exec: ExecChannel((_) => const LocalExecutor()),
    },
  );

  /// The [ApiError] type [call] fails with, and checks it took under [within].
  Future<String> errorType(
    Future<Object?> Function() call, {
    Duration within = const Duration(seconds: 8),
  }) async {
    final watch = Stopwatch()..start();
    try {
      await call();
    } catch (e) {
      expect(watch.elapsed, lessThan(within), reason: 'failed in time');
      return apiErrorOf(e).type;
    }
    fail('the call succeeded');
  }

  /// A port nothing listens on, from a socket bound and closed again.
  Future<int> closedTcpPort() async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = s.port;
    await s.close();
    return port;
  }

  Device shelly(int port) => Device(
    id: 'heater',
    name: 'Heater',
    driverId: 'shelly_plus_switch',
    host: '127.0.0.1',
    port: port,
    stableId: 'shellyplus1-heater',
  );

  Device wiz(int port) => Device(
    id: 'desk_lamp',
    name: 'Desk lamp',
    driverId: 'philips_wiz_udp',
    host: '127.0.0.1',
    port: port,
    state: const {'state': true, 'dimming': 30},
  );

  group('HTTP', () {
    test('connection refused is a timeout, and healing is asked', () async {
      await store.put(shelly(await closedTcpPort()));
      var looked = 0;
      final s = service(
        locator: (_, _) async {
          looked++;
          return null;
        },
      );
      expect(
        await errorType(() => s.invoke('heater', 'power', {'value': true})),
        'timeout',
      );
      expect(looked, 1);
    });

    test('a server that accepts and never answers is a timeout', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final held = <Socket>[];
      server.listen(held.add);
      addTearDown(() async {
        for (final s in held) {
          s.destroy();
        }
        await server.close();
      });
      await store.put(shelly(server.port));
      expect(
        await errorType(
          () => service().invoke('heater', 'power', {'value': true}),
        ),
        'timeout',
      );
    });

    test('a reply cut off part way is a device error', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((s) {
        s.listen((_) {
          s.write(
            'HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n'
            'Content-Length: 200\r\n\r\n{"was_on": fal',
          );
          unawaited(
            s.flush().catchError((Object _) {}).whenComplete(s.destroy),
          );
        }, onError: (_) {});
      });
      addTearDown(server.close);
      await store.put(shelly(server.port));
      expect(
        await errorType(
          () => service().invoke('heater', 'power', {'value': true}),
        ),
        'device_error',
      );
    });

    test('a 500 is a device error, and the next command still runs', () async {
      var fail = true;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        req.response.statusCode = fail ? 500 : 200;
        req.response.write(fail ? 'boom' : '{"was_on": false}');
        await req.response.close();
      });
      addTearDown(() => server.close(force: true));
      await store.put(shelly(server.port));
      final s = service();
      expect(
        await errorType(() => s.invoke('heater', 'power', {'value': true})),
        'device_error',
      );
      fail = false;
      final ok = await s.invoke('heater', 'power', {'value': true});
      expect(ok.device.state['output'], true);
    });

    test('a poll answered with something that is not JSON leaves the state '
        'as it was', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        req.response.write('<html>not json</html>');
        await req.response.close();
      });
      addTearDown(() => server.close(force: true));
      await store.put(
        shelly(server.port).copyWith(state: const {'output': true}),
      );
      final device = await service().refreshState('heater');
      expect(device.state, {'output': true});
    });
  });

  group('UDP', () {
    test('a device that never answers is a timeout after its retries, and '
        'the next command is not held up by it', () async {
      final silent = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      var received = 0;
      silent.listen((e) {
        if (e == RawSocketEvent.read && silent.receive() != null) received++;
      });
      addTearDown(silent.close);
      await store.put(wiz(silent.port));
      final s = service();
      final first = errorType(
        () => s.invoke('desk_lamp', 'brightness', {'value': 50}),
      );
      final queued = errorType(
        () => s.invoke('desk_lamp', 'brightness', {'value': 60}),
      );
      expect(await first, 'timeout');
      expect(await queued, 'timeout');
      expect(received, 6, reason: 'timeoutMs 500 with 2 retries, each');
      expect((await store.get('desk_lamp'))!.state['dimming'], 30);
    });

    test('a reply that is not JSON is not taken as the answer', () async {
      final bulb = await UdpTransport.bind();
      addTearDown(bulb.close);
      bulb.incoming.listen(
        (d) => bulb.send(d.address, d.port, utf8.encode('{"method": "setPi')),
      );
      await store.put(wiz(bulb.localPort));
      expect(
        await errorType(
          () => service().invoke('desk_lamp', 'brightness', {'value': 50}),
        ),
        'timeout',
      );
      expect((await store.get('desk_lamp'))!.state['dimming'], 30);
    });

    test('an error reply is a device error that names it', () async {
      final bulb = await UdpTransport.bind();
      addTearDown(bulb.close);
      bulb.incoming.listen((d) {
        final m = jsonDecode(d.text) as Map;
        bulb.send(
          d.address,
          d.port,
          utf8.encode(
            jsonEncode({
              'method': m['method'],
              'error': {'code': -32601, 'message': 'Method not found'},
            }),
          ),
        );
      });
      await store.put(wiz(bulb.localPort));
      final s = service();
      final type = await errorType(
        () => s.sendCommand('desk_lamp', const {'method': 'getPilot'}),
      );
      expect(type, 'device_error');
    });
  });

  group('Tuya', () {
    Future<void> addPlug(int port) async {
      await store.put(
        Device(
          id: 'plug',
          name: 'Plug',
          driverId: 'tuya_plug',
          host: '127.0.0.1',
          port: port,
          settings: const {'devId': 'bf0123456789abcdef'},
        ),
      );
      await secrets.write(
        deviceSecretKey('plug', 'localKey'),
        '0123456789abcdef',
      );
    }

    test('connection refused is a timeout', () async {
      await addPlug(await closedTcpPort());
      expect(
        await errorType(
          () => service().invoke('plug', 'power', {'value': true}),
        ),
        'timeout',
      );
    });

    test('a device that sends half a frame and hangs up is a timeout, and '
        'the next command connects again', () async {
      var connections = 0;
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((s) {
        connections++;
        s.listen((_) {
          s.add([0x00, 0x00, 0x55, 0xaa, 0x00, 0x00]);
          unawaited(
            s.flush().catchError((Object _) {}).whenComplete(s.destroy),
          );
        }, onError: (_) {});
      });
      addTearDown(server.close);
      await addPlug(server.port);
      final s = service();
      expect(
        await errorType(() => s.invoke('plug', 'power', {'value': true})),
        'timeout',
      );
      final before = connections;
      expect(
        await errorType(() => s.invoke('plug', 'power', {'value': false})),
        'timeout',
      );
      expect(connections, greaterThan(before));
    });
  });

  group('exec', () {
    test('a program this machine does not have is a device error', () async {
      registry.register({
        'schemaVersion': 1,
        'id': 'missing_tool',
        'name': 'Missing tool',
        'category': 'computer',
        'transport': {'type': 'exec'},
        'capabilities': [
          {
            'id': 'go',
            'type': 'action',
            'label': 'Go',
            'command': ['/nonexistent/omni-tool', 'go'],
          },
        ],
      });
      await store.put(
        const Device(
          id: 'box',
          name: 'Box',
          driverId: 'missing_tool',
          host: 'local',
        ),
      );
      expect(
        await errorType(() => service().invoke('box', 'go', const {})),
        'device_error',
      );
    });
  });
}
