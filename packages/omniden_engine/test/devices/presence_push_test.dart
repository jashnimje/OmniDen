import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import 'fake_mdns.dart';

void main() {
  test(
    'built-in omniden_presence manifest parses and filters _http._tcp',
    () async {
      final registry = DriverRegistry.withBuiltIns();
      final manifest = registry['omniden_presence'];
      expect(manifest, isNotNull);
      expect(manifest!.transport.type, TransportType.http);
      expect(
        manifest.discovery.single.config['instancePrefix'],
        'omniden-presence',
      );

      const matchInstance = 'omniden-presence._http._tcp.local';
      const otherInstance = 'hp-laserjet._http._tcp.local';
      final mdns = FakeMdns([
        ptr('_http._tcp', matchInstance),
        srv(matchInstance, 'omniden-presence.local', 80),
        a('omniden-presence.local', '192.168.1.77'),
        ptr('_http._tcp', otherInstance),
        srv(otherInstance, 'printer.local', 80),
        a('printer.local', '192.168.1.99'),
      ]);
      final discovery = DeviceDiscovery(
        udp: UdpDiscovery(await UdpTransport.bind()),
        mdns: MdnsDiscovery(
          client: () => mdns,
          resolveTimeout: const Duration(milliseconds: 500),
        ),
      );
      final hits = await discovery.discover(
        manifest,
        window: const Duration(milliseconds: 200),
      );
      expect(hits, hasLength(1));
      expect(hits.single.host, '192.168.1.77');
      expect(hits.single.port, 80);
      expect(hits.single.stableId, 'omniden-presence');
    },
  );

  test('PresencePushManager receives WebSocket events, updates state and reconnects', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final sockets = <WebSocket>[];
    final connected = StreamController<void>.broadcast();
    server.listen((req) async {
      if (WebSocketTransformer.isUpgradeRequest(req)) {
        final ws = await WebSocketTransformer.upgrade(req);
        sockets.add(ws);
        connected.add(null);
      } else {
        req.response.statusCode = 404;
        await req.response.close();
      }
    });

    final store = InMemoryDeviceStore();
    final devices = DeviceService(
      registry: DriverRegistry.withBuiltIns(),
      store: store,
      channels: const {},
    );
    const node = Device(
      id: 'room_presence_1',
      name: 'Room Presence',
      driverId: presenceDriverId,
      host: '127.0.0.1',
      stableId: 'omniden-presence',
    );
    await store.put(node);

    final raised = <(String, String)>[];
    final push = PresencePushManager(
      devices: devices,
      port: server.port,
      backoffDelays: const [Duration(milliseconds: 50)],
      onEvent: (id, key, _) => raised.add((id, key)),
    );

    try {
      final firstConnect = connected.stream.first;
      await push.watch([node]);
      await firstConnect;

      final motion = devices.events.firstWhere(
        (e) => e.device.id == node.id && e.device.state['occupied'] == true,
      );
      sockets.first.add(
        jsonEncode({
          'event': 'MOTION_OCCUPIED',
          'app': 'omniden',
          'node': 'room_presence_1',
          'mode': 'AUTO_PRESENCE',
          'occupied': true,
          'alarm': false,
          'uptime_s': 10,
        }),
      );
      final updated = await motion;
      expect(updated.device.state['mode'], 'AUTO_PRESENCE');
      expect(raised, [(node.id, 'motion_occupied')]);

      // Drop first socket and verify reconnect handles subsequent INTRUDER_ALERT.
      final secondConnect = connected.stream.first;
      await sockets.first.close();
      await secondConnect;

      final alert = devices.events.firstWhere(
        (e) => e.device.id == node.id && e.device.state['alarm'] == true,
      );
      sockets.last.add(
        jsonEncode({
          'event': 'INTRUDER_ALERT',
          'app': 'omniden',
          'node': 'room_presence_1',
          'mode': 'ARMED_AWAY',
          'occupied': true,
          'alarm': true,
          'uptime_s': 30,
        }),
      );
      await alert;
      expect(raised, [
        (node.id, 'motion_occupied'),
        (node.id, 'intruder_alert'),
      ]);
    } finally {
      await push.stop();
      await connected.close();
      await server.close(force: true);
    }
  });

  test(
    'HTTP arm/disarm/home actions update omniden_presence state from reply',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final mode = req.uri.path == '/arm' ? 'ARMED_AWAY' : 'AUTO_PRESENCE';
        final occupied = req.uri.path == '/home';
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'app': 'omniden',
              'node': 'room_presence_1',
              'mode': mode,
              'occupied': occupied,
              'alarm': false,
              'uptime_s': 42,
            }),
          );
        await req.response.close();
      });

      final store = InMemoryDeviceStore();
      final devices = DeviceService(
        registry: DriverRegistry.withBuiltIns(),
        store: store,
        channels: {TransportType.http: HttpChannel()},
      );
      await store.put(
        Device(
          id: 'room_presence_1',
          name: 'Room Presence',
          driverId: presenceDriverId,
          host: '127.0.0.1',
          port: server.port,
        ),
      );

      try {
        final armed = await devices.invoke('room_presence_1', 'arm', const {});
        expect(armed.device.state['mode'], 'ARMED_AWAY');
        expect(armed.device.state['occupied'], false);

        final home = await devices.invoke('room_presence_1', 'home', const {});
        expect(home.device.state['mode'], 'AUTO_PRESENCE');
        expect(home.device.state['occupied'], true);
      } finally {
        await server.close(force: true);
      }
    },
  );
}
