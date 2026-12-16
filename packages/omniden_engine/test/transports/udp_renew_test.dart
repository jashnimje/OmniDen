import 'dart:async';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

/// A socket that sends nothing until [blocked] is cleared, as a socket
/// opened before the system granted local network access does.
class _FakeSocket extends Stream<RawSocketEvent> implements RawDatagramSocket {
  _FakeSocket(this.port, {required this.blocked});

  @override
  final int port;
  final bool blocked;
  final sent = <List<int>>[];
  bool closed = false;
  final _events = StreamController<RawSocketEvent>();

  @override
  bool broadcastEnabled = false;

  @override
  int send(List<int> buffer, InternetAddress address, int port) {
    if (blocked) return 0;
    sent.add(buffer);
    return buffer.length;
  }

  @override
  Datagram? receive() => null;

  @override
  void close() {
    closed = true;
    unawaited(_events.close());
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

/// A socket the system will not let send, as Android does without the
/// local network permission: nothing goes out, the refusal (EPERM) comes
/// back on the socket's stream, and Dart closes the socket after it.
class _RefusingSocket extends Stream<RawSocketEvent>
    implements RawDatagramSocket {
  _RefusingSocket(this.port);

  @override
  final int port;
  bool closed = false;
  final _events = StreamController<RawSocketEvent>();

  @override
  bool broadcastEnabled = false;

  @override
  int send(List<int> buffer, InternetAddress address, int port) {
    if (closed) return 0;
    _events.addError(
      const SocketException(
        'send refused',
        osError: OSError('Operation not permitted', 1),
      ),
    );
    close();
    return 0;
  }

  @override
  Datagram? receive() => null;

  @override
  void close() {
    if (closed) return;
    closed = true;
    unawaited(_events.close());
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

void main() {
  test('a socket that sends nothing is renewed on the same port and the '
      'send goes out', () async {
    final sockets = <_FakeSocket>[];
    final udp = await UdpTransport.bind(
      port: 38900,
      binder: (port) async {
        final s = _FakeSocket(port, blocked: sockets.isEmpty);
        sockets.add(s);
        return s;
      },
    );
    final bulb = InternetAddress('192.168.1.20');
    expect(
      () => udp.send(bulb, 38899, [1, 2, 3]),
      throwsA(isA<UdpNotSentException>()),
    );
    await udp.sendWhenReady(bulb, 38899, [4, 5, 6]);
    expect(sockets, hasLength(2));
    expect(sockets.first.closed, isTrue);
    expect(sockets.last.port, 38900);
    expect(sockets.last.sent, [
      [4, 5, 6],
    ]);
    udp.send(bulb, 38899, [7]);
    expect(sockets.last.sent.last, [7]);
    expect(sockets, hasLength(2), reason: 'a working socket is not renewed');
    udp.close();
  });

  test('a renewal that cannot bind fails only the send that needed it, '
      'and a later send renews again', () async {
    final sockets = <_FakeSocket>[];
    var bindFails = false;
    final udp = await UdpTransport.bind(
      port: 38901,
      binder: (port) async {
        if (bindFails) throw const SocketException('no network');
        final s = _FakeSocket(port, blocked: sockets.isEmpty);
        sockets.add(s);
        return s;
      },
    );
    final bulb = InternetAddress('192.168.1.20');
    bindFails = true;
    // A plain send starts the renewal in the background. Its failure must
    // not become an uncaught error, which would end the engine's isolate.
    expect(
      () => udp.send(bulb, 38899, [1]),
      throwsA(isA<UdpNotSentException>()),
    );
    await Future<void>.delayed(Duration.zero);
    await expectLater(
      udp.sendWhenReady(bulb, 38899, [2]),
      throwsA(isA<SocketException>()),
    );
    bindFails = false;
    await udp.sendWhenReady(bulb, 38899, [3]);
    expect(sockets.last.sent, [
      [3],
    ]);
    udp.close();
  });

  test('a request the system will not send (host down) is a timeout that '
      'address healing acts on, not a socket error', () async {
    // Dart reports a refused send (EHOSTDOWN, ENETUNREACH) by sending 0
    // bytes, so every socket here refuses, the renewed one too.
    final udp = await UdpTransport.bind(
      binder: (port) async => _FakeSocket(40001, blocked: true),
    );
    await expectLater(
      udp.request(
        InternetAddress('192.168.1.20'),
        38899,
        [9],
        timeout: const Duration(milliseconds: 20),
        retries: 1,
      ),
      throwsA(
        isA<TransportTimeoutException>()
            .having((e) => e.mayHaveMoved, 'mayHaveMoved', isTrue)
            .having((e) => e.message, 'message', contains('2 attempts')),
      ),
    );
    udp.close();
  });

  test('a WiZ bulb whose old address the system will not send to is '
      'looked up again by its MAC', () async {
    final udp = await UdpTransport.bind(
      binder: (port) async => _FakeSocket(40002, blocked: true),
    );
    addTearDown(udp.close);
    final store = InMemoryDeviceStore();
    await store.put(
      const Device(
        id: 'desk_lamp',
        name: 'Desk lamp',
        driverId: 'philips_wiz_udp',
        host: '192.168.1.20',
        stableId: 'a8bb50aabbcc',
      ),
    );
    final asked = <String>[];
    final service = DeviceService(
      registry: DriverRegistry.withBuiltIns(),
      store: store,
      channels: {TransportType.udp: UdpJsonChannel(udp)},
      locator: (_, stableId) async {
        asked.add(stableId);
        return null;
      },
    );
    await expectLater(
      service.invoke('desk_lamp', 'power', {'value': true}),
      throwsA(isA<TransportTimeoutException>()),
    );
    expect(asked, ['a8bb50aabbcc']);
  });

  test('a request after a blocked start still reaches the device', () async {
    final sockets = <_FakeSocket>[];
    final udp = await UdpTransport.bind(
      binder: (port) async {
        final s = _FakeSocket(
          port == 0 ? 40000 : port,
          blocked: sockets.isEmpty,
        );
        sockets.add(s);
        return s;
      },
    );
    await expectLater(
      udp.request(InternetAddress('192.168.1.20'), 38899, [
        9,
      ], timeout: const Duration(milliseconds: 20)),
      throwsA(isA<TransportTimeoutException>()),
    );
    expect(sockets.last.sent, [
      [9],
    ], reason: 'the renewed socket sent it; no reply comes in this test');
    udp.close();
  });

  test('while the permission stays refused, each request renews a bounded '
      'number of times and nothing renews between requests', () async {
    var binds = 0;
    final udp = await UdpTransport.bind(
      binder: (port) async {
        binds++;
        return _RefusingSocket(41000);
      },
    );
    addTearDown(udp.close);
    final perRequest = <int>[];
    for (var i = 0; i < 3; i++) {
      final before = binds;
      await expectLater(
        udp.request(InternetAddress('192.168.1.20'), 38899, [
          9,
        ], timeout: const Duration(milliseconds: 5)),
        throwsA(isA<LocalNetworkRefusedException>()),
      );
      perRequest.add(binds - before);
    }
    expect(perRequest.every((n) => n <= 2), isTrue, reason: '$perRequest');
    final idle = binds;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(binds, idle, reason: 'no send, no renewal');
  });
}
