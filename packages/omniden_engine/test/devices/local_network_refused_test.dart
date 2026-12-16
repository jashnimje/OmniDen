import 'dart:async';
import 'dart:io';

import 'package:multicast_dns/multicast_dns.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/devices/discovery/thing_finder.dart';
import 'package:test/test.dart';

const _refused = SocketException(
  'Send failed',
  osError: OSError('Operation not permitted', 1),
);

/// A datagram socket the system refuses every send on, as Android 17 does
/// without the local network permission: `send` answers 0, the error comes
/// on the socket's stream from a microtask, and Dart closes the socket.
class _RefusingSocket extends Stream<RawSocketEvent>
    implements RawDatagramSocket {
  final _events = StreamController<RawSocketEvent>(sync: true);
  var sends = 0;
  var closed = false;

  @override
  bool broadcastEnabled = false;

  @override
  bool multicastLoopback = true;

  @override
  int multicastHops = 1;

  @override
  InternetAddress get address => InternetAddress.anyIPv4;

  @override
  int get port => 5353;

  @override
  void joinMulticast(InternetAddress group, [NetworkInterface? interface]) {}

  @override
  int send(List<int> buffer, InternetAddress address, int port) {
    if (closed) return 0;
    sends++;
    scheduleMicrotask(() {
      if (!_events.isClosed) _events.addError(_refused);
      close();
    });
    return 0;
  }

  @override
  Datagram? receive() => null;

  @override
  void close() {
    if (closed) return;
    closed = true;
    Timer.run(_events.close);
  }

  @override
  StreamSubscription<RawSocketEvent> listen(
    void Function(RawSocketEvent event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _events.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The real mDNS client on sockets the system refuses.
MDnsClient _refusedClient(List<_RefusingSocket> sockets) => MDnsClient(
  rawDatagramSocketFactory:
      (
        host,
        int port, {
        bool reuseAddress = true,
        bool reusePort = false,
        int ttl = 1,
      }) async {
        final s = _RefusingSocket();
        sockets.add(s);
        return s;
      },
);

void main() {
  final drivers = DriverRegistry.withBuiltIns();
  final shelly = drivers['shelly_plus_switch']!;
  final hue = drivers['philips_hue_light']!;
  final wiz = drivers['philips_wiz_udp']!;

  test('an mDNS browse the system refuses throws the refusal for the sweep '
      'to report, and nothing escapes as an uncaught error', () async {
    final sockets = <_RefusingSocket>[];
    final uncaught = <Object>[];
    Object? thrown;
    await runZonedGuarded(() async {
      try {
        await MdnsDiscovery(client: () => _refusedClient(sockets))
            .browse('_shelly._tcp', window: const Duration(milliseconds: 50));
      } catch (e) {
        thrown = e;
      }
    }, (e, _) => uncaught.add(e));
    await pumpEventQueue();
    expect(sockets.first.sends, greaterThan(0));
    expect(uncaught, isEmpty);
    expect(thrown, isA<SocketException>());
    expect(isLocalNetworkRefusal(thrown!), isTrue);
  });

  test('a sweep whose mDNS and UDP probes are refused says it needs local '
      'network access', () async {
    final sockets = <_RefusingSocket>[];
    final udp = await UdpTransport.bind(binder: (_) async => _RefusingSocket());
    addTearDown(udp.close);
    final discovery = DeviceDiscovery(
      udp: UdpDiscovery(
        udp,
        targets: () async => [InternetAddress('192.168.1.255')],
      ),
      mdns: MdnsDiscovery(client: () => _refusedClient(sockets)),
    );
    final sweep = await discovery.discoverAll(
      [shelly, wiz],
      window: const Duration(milliseconds: 50),
      methods: {'mdns', 'udp_broadcast'},
    );
    expect(sweep.localNetworkRefused, isTrue);
    expect(sweep.failures, hasLength(2));
    expect(sweep.failures, everyElement(contains(localNetworkRefusedText)));
    await expectLater(
      discovery.discover(hue, window: const Duration(milliseconds: 50)),
      throwsA(
        isA<ApiError>().having((e) => e.type, 'type', 'needs_local_network'),
      ),
    );
  });

  test('thing.add says it needs local network access when the look was '
      'refused', () async {
    final sockets = <_RefusingSocket>[];
    final finder = ThingFinder(
      discovery: DeviceDiscovery(
        udp: UdpDiscovery(
          await UdpTransport.bind(binder: (_) async => _RefusingSocket()),
          targets: () async => [InternetAddress('192.168.1.255')],
        ),
        mdns: MdnsDiscovery(client: () => _refusedClient(sockets)),
      ),
      serial: (_, _) async => const [],
    );
    final found = await finder.find(
      [shelly],
      devices: const [],
      window: const Duration(milliseconds: 50),
      methods: {'mdns'},
    );
    expect(found.toJson()['needsLocalNetwork'], isTrue);
  });
}
