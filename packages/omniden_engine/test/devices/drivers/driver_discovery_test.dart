import 'dart:convert';
import 'dart:io';

import 'package:multicast_dns/multicast_dns.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/devices/discovery/ssdp_discovery.dart';
import 'package:test/test.dart';

import '../fake_mdns.dart';

/// Every discovery method of every built-in driver, run through
/// [DeviceDiscovery] against loopback or in-process fakes: what it finds,
/// the stable id it reads, and what it drops or fails with.
void main() {
  final registry = DriverRegistry.withBuiltIns();
  final byMethod = <String, List<(DriverManifest, DiscoverySpec)>>{};
  for (final d in registry.all) {
    for (final spec in d.discovery) {
      (byMethod[spec.method] ??= []).add((d, spec));
    }
  }
  const window = Duration(milliseconds: 150);
  late UdpTransport udp;

  setUp(() async => udp = await UdpTransport.bind());
  tearDown(() => udp.close());

  test('every method a built-in declares is tested here', () {
    expect(byMethod.keys.toSet(), {
      'mdns',
      'ssdp',
      'udp_broadcast',
      'tuya_broadcast',
      'serial',
    });
    // Serial discovery stays with the serial channel, which asks each port
    // for a board hello: discovery_sweep_test.dart and board_test.dart.
    expect(byMethod['serial']!.map((e) => e.$1.id), ['omniden_board']);
  });

  test('the drivers with no discovery are added by address or are virtual', () {
    expect(
      {
        for (final d in registry.all)
          if (d.discovery.isEmpty) d.id,
      },
      {
        'ir_remote',
        'lg_webos_tv',
        'linux_host',
        'macos_host',
        'mqtt_sensor',
        'mqtt_switch',
        'nfc_tag',
        'person',
        'phone',
        'place',
        'samsung_tizen_tv',
        'shelly_gen1_relay',
        'tasmota_mqtt',
        'weather',
        'zigbee2mqtt_device',
      },
    );
  });

  group('mdns', () {
    for (final (driver, spec) in byMethod['mdns']!) {
      final service = spec.config['service'] as String;
      final idTxt = spec.config['idTxt'] as String?;
      final idInstance = spec.config['idInstance'] == true;
      // A driver that only takes names with its own prefix gets one.
      final prefix = spec.config['instancePrefix'] as String?;
      final label = prefix == null
          ? 'fixture-${driver.id.replaceAll('_', '-')}'
          : '$prefix-fixture';
      final instance = '$label.$service.local';
      List<ResourceRecord> records({String address = '192.168.1.50'}) => [
        ptr(service, instance),
        srv(instance, '$label.local', 4242),
        txt(instance, ['${idTxt ?? 'other'}=FixtureId01', 'extra=1']),
        a('$label.local', address),
      ];
      DeviceDiscovery discovery(FakeMdns mdns) => DeviceDiscovery(
        udp: UdpDiscovery(udp, targets: () async => const []),
        mdns: MdnsDiscovery(client: () => mdns),
        ownAddresses: () async => const {},
      );
      final stableId = idInstance
          ? label
          : (idTxt == null ? null : 'FixtureId01');

      test('${driver.id} is found on $service with its stable id', () async {
        final mdns = FakeMdns(records());
        final found = await discovery(mdns).discover(driver, window: window);
        expect(found, hasLength(1));
        final d = found.single;
        expect(d.host, '192.168.1.50');
        expect(d.port, 4242);
        expect(d.method, 'mdns');
        expect(d.stableId, stableId);
        expect(mdns.queries.first, contains(service));
        if (stableId != null) {
          expect(
            await discovery(FakeMdns(records())).locator(driver, stableId),
            '192.168.1.50',
          );
        }
      });

      test(
        '${driver.id}: an instance off the local network is dropped',
        () async {
          final found = await discovery(FakeMdns(records(address: '8.8.8.8')))
              .discover(driver, window: window);
          expect(found, isEmpty);
        },
      );

      test('${driver.id}: a browse that cannot run is reported', () async {
        final failing = discovery(FakeMdns(records(), failLookups: true));
        final sweep = await failing.discoverAll(
          [driver],
          window: window,
          methods: {'mdns'},
        );
        expect(sweep.found[driver.id], isEmpty);
        expect(sweep.failures.single, contains('mdns discovery cannot open'));
        if (driver.discovery.length == 1) {
          await expectLater(
            failing.discover(driver, window: window),
            throwsA(
              isA<ApiError>().having((e) => e.type, 'type', 'unavailable'),
            ),
          );
        }
      });
    }
  });

  group('ssdp', () {
    late _SsdpResponder responder;

    setUp(() async => responder = await _SsdpResponder.start());
    tearDown(() => responder.close());

    DeviceDiscovery discovery() => DeviceDiscovery(
      udp: UdpDiscovery(udp, targets: () async => const []),
      ssdp: SsdpDiscovery(
        targets: () async => [InternetAddress.loopbackIPv4],
        port: responder.port,
      ),
      ownAddresses: () async => const {},
    );

    for (final (driver, spec) in byMethod['ssdp']!) {
      final st = spec.config['st'] as String;
      final usn = st == 'roku:ecp'
          ? 'uuid:roku:ecp:FIXTURE0001'
          : 'uuid:FIXTURE0001::$st';

      test('${driver.id} answers an M-SEARCH for $st with its id', () async {
        responder.replies[st] = [_ssdpReply(st, usn)];
        final found = await discovery().discover(driver, window: window);
        expect(responder.searches, everyElement(contains('ST: $st\r\n')));
        expect(found.single.stableId, 'FIXTURE0001');
        expect(found.single.host, '127.0.0.1');
        expect(found.single.method, 'ssdp');
      });

      test('${driver.id}: a reply naming another target is dropped', () async {
        responder.replies[st] = [_ssdpReply('urn:other:device:1', usn)];
        expect(await discovery().discover(driver, window: window), isEmpty);
      });

      test('${driver.id}: a reply that is not 200 OK is dropped', () async {
        responder.replies[st] = [
          _ssdpReply(st, usn).replaceFirst('200 OK', '404 Not Found'),
          'not ssdp at all',
        ];
        expect(await discovery().discover(driver, window: window), isEmpty);
      });
    }
  });

  group('udp_broadcast', () {
    for (final (driver, spec) in byMethod['udp_broadcast']!) {
      final match = spec.config['matchJsonPath'] as String;
      final idPath = spec.config['idJsonPath'] as String;
      final reply = _merge(
        _placeAt(match, match == idPath ? 'fixture0001' : 'yes'),
        _placeAt(idPath, 'fixture0001'),
      );

      Future<(UdpTransport, List<String>)> responder(
        Object? Function() answer,
      ) async {
        final socket = await UdpTransport.bind();
        final probes = <String>[];
        socket.incoming.listen((d) {
          probes.add(d.text);
          final a = answer();
          socket.send(
            d.address,
            d.port,
            utf8.encode(a is String ? a : jsonEncode(a)),
          );
        });
        addTearDown(socket.close);
        return (socket, probes);
      }

      Future<List<DiscoveredDevice>> discover(UdpTransport device) =>
          UdpDiscovery(
            udp,
            targets: () async => [InternetAddress.loopbackIPv4],
          ).discover(driver, window: window, portOverride: device.localPort);

      test('${driver.id} answers its probe and is found by its id', () async {
        final (device, probes) = await responder(() => reply);
        final found = await discover(device);
        expect(found.single.stableId, 'fixture0001');
        expect(found.single.host, '127.0.0.1');
        final sent = switch (spec.config['probes']) {
          final List list => list,
          _ => [spec.config['probe']],
        };
        for (final p in sent) {
          expect(probes, contains(jsonEncode(p)));
        }
      });

      test('${driver.id}: a reply without $match is not this driver', () async {
        final (device, _) = await responder(() => {'other': 'device'});
        expect(await discover(device), isEmpty);
      });

      test('${driver.id}: a reply that is not JSON is dropped', () async {
        final (device, _) = await responder(() => 'garbage {');
        expect(await discover(device), isEmpty);
      });
    }
  });

  group('tuya_broadcast', () {
    for (final (driver, _) in byMethod['tuya_broadcast']!) {
      test('${driver.id} takes an announcement by its gwId', () async {
        final discovery = DeviceDiscovery(
          udp: UdpDiscovery(udp, targets: () async => const []),
          tuya: _HeardTuya([
            const TuyaSighting(
              '192.168.1.77',
              TuyaBroadcast(
                gwId: 'bf0123456789abcdef',
                json: {'gwId': 'bf0123456789abcdef', 'ip': '192.168.1.99'},
              ),
            ),
          ]),
          tuyaMinimumWindow: Duration.zero,
          tuyaLocateWindow: window,
          ownAddresses: () async => const {},
        );
        final found = await discovery.discover(driver, window: window);
        expect(found.single.stableId, 'bf0123456789abcdef');
        expect(found.single.host, '192.168.1.77');
        expect(found.single.method, 'tuya_broadcast');
        expect(
          await discovery.locator(driver, 'BF0123456789ABCDEF'),
          '192.168.1.77',
        );
      });

      test(
        '${driver.id}: ports another program holds are unavailable',
        () async {
          final discovery = DeviceDiscovery(
            udp: UdpDiscovery(udp, targets: () async => const []),
            tuya: _HeardTuya(const [], fail: true),
            tuyaMinimumWindow: Duration.zero,
            ownAddresses: () async => const {},
          );
          await expectLater(
            discovery.discover(driver, window: window),
            throwsA(
              isA<ApiError>().having(
                (e) => e.message,
                'message',
                contains('Another program holds the ports'),
              ),
            ),
          );
        },
      );
    }
  });
}

/// A Tuya listener that has already heard [heard], or cannot bind.
class _HeardTuya extends TuyaDiscovery {
  _HeardTuya(this.heard, {this.fail = false});

  final List<TuyaSighting> heard;
  final bool fail;

  @override
  Future<List<TuyaSighting>> discover({
    Duration window = const Duration(seconds: 6),
  }) async {
    if (fail) throw const SocketException('address in use');
    return heard;
  }

  @override
  Future<String?> locate(
    String gwId, {
    Duration window = const Duration(seconds: 6),
  }) async => heard
      .where((s) => s.broadcast.gwId.toLowerCase() == gwId.toLowerCase())
      .firstOrNull
      ?.host;
}

/// A loopback SSDP responder answering each M-SEARCH with [replies] for its
/// ST.
class _SsdpResponder {
  _SsdpResponder._(this._socket) {
    _socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final d = _socket.receive();
      if (d == null) return;
      final text = ascii.decode(d.data);
      searches.add(text);
      final st = RegExp(
        r'^ST: (.+)$',
        multiLine: true,
      ).firstMatch(text)?.group(1)?.trim();
      for (final reply in replies[st] ?? const <String>[]) {
        _socket.send(ascii.encode(reply), d.address, d.port);
      }
    });
  }

  static Future<_SsdpResponder> start() async => _SsdpResponder._(
    await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0),
  );

  final RawDatagramSocket _socket;
  final searches = <String>[];
  final replies = <String, List<String>>{};

  int get port => _socket.port;

  void close() => _socket.close();
}

String _ssdpReply(String st, String usn) =>
    'HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=1800\r\nST: $st\r\n'
    'LOCATION: http://127.0.0.1:1400/description.xml\r\nUSN: $usn\r\n\r\n';

/// [value] placed at a simple JSONPath such as `$.result.mac`.
Map<String, Object?> _placeAt(String path, Object value) {
  final keys = path.substring(2).split('.');
  Object? node = value;
  for (final k in keys.reversed) {
    node = {k: node};
  }
  return node! as Map<String, Object?>;
}

Map<String, Object?> _merge(Map<String, Object?> a, Map<String, Object?> b) => {
  ...a,
  for (final MapEntry(:key, :value) in b.entries)
    key: a[key] is Map && value is Map
        ? _merge(
            Map<String, Object?>.from(a[key] as Map),
            Map<String, Object?>.from(value),
          )
        : value,
};
