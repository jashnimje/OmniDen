import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/error_of.dart';
import 'package:test/test.dart';

const _refused = SocketException(
  'Send failed',
  osError: OSError('Operation not permitted', 1),
);

/// A datagram socket that behaves as Dart's does when the system refuses a
/// send: `send` answers 0, the error arrives on the socket's stream from a
/// microtask in the sender's zone, and the socket closes after it. A closed
/// socket answers 0 to every send and hears nothing, without an error.
/// That is `_NativeSocket.send` and `reportError` in the Dart SDK.
class _DartLikeSocket extends Stream<RawSocketEvent>
    implements RawDatagramSocket {
  _DartLikeSocket(this.port, {required this.refuse, this.answer});

  @override
  final int port;

  /// Whether the system refuses this send (no local network access).
  final bool Function() refuse;

  /// Answers a send that went out, as the device would.
  final Datagram? Function(List<int> bytes, InternetAddress to, int port)?
  answer;

  final sent = <List<int>>[];
  final _inbox = <Datagram>[];
  var closed = false;
  final _events = StreamController<RawSocketEvent>(sync: true);

  @override
  bool broadcastEnabled = false;

  @override
  int send(List<int> buffer, InternetAddress address, int port) {
    if (closed) return 0;
    if (refuse()) {
      scheduleMicrotask(() {
        if (!_events.isClosed) _events.addError(_refused);
        close();
      });
      return 0;
    }
    sent.add(buffer);
    if (answer?.call(buffer, address, port) case final reply?) {
      Timer.run(() => deliver(reply));
    }
    return buffer.length;
  }

  /// An error the system reports on the socket outside a send (a failed
  /// read), after which Dart closes it.
  void fail() {
    _events.addError(_refused);
    close();
  }

  /// A datagram arriving at this socket.
  void deliver(Datagram d) {
    if (closed) return;
    _inbox.add(d);
    _events.add(RawSocketEvent.read);
  }

  @override
  Datagram? receive() => _inbox.isEmpty ? null : _inbox.removeAt(0);

  /// Closing takes effect at once, and the stream ends later, as the
  /// system's close is reported back.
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

final _bulb = InternetAddress('192.168.1.20');

Datagram _echo(List<int> bytes, InternetAddress to, int port) =>
    Datagram(Uint8List.fromList(bytes), to, port);

/// A zone that keeps its microtasks until [run] is called, as a widget
/// test's fake clock does between pumps.
class _HeldZone {
  final held = <void Function()>[];

  late final zone = Zone.current.fork(
    specification: ZoneSpecification(
      scheduleMicrotask: (self, parent, zone, f) => held.add(f),
    ),
  );
}

void main() {
  test('a socket Dart closed after an error is renewed at once, so pushes '
      'are heard again before anything else is sent', () async {
    final sockets = <_DartLikeSocket>[];
    final udp = await UdpTransport.bind(
      port: 38900,
      binder: (port) async {
        final s = _DartLikeSocket(port, refuse: () => false);
        sockets.add(s);
        return s;
      },
    );
    addTearDown(udp.close);
    sockets.single.fail();
    // Nothing is sent: a push from a board or a bulb must still land.
    await pumpEventQueue();
    expect(sockets, hasLength(2));
    expect(sockets.first.closed, isTrue);
    expect(sockets.last.port, 38900);
    final heard = udp.incoming.first;
    sockets.last.deliver(Datagram(Uint8List.fromList([7]), _bulb, 38899));
    expect((await heard).bytes, [7]);
  });

  test('a renewal runs in the zone the transport was bound in, not the zone '
      'of the caller whose send failed', () async {
    var granted = false;
    final sockets = <_DartLikeSocket>[];
    final udp = await UdpTransport.bind(
      binder: (port) async {
        final s = _DartLikeSocket(40100, refuse: () => !granted, answer: _echo);
        sockets.add(s);
        return s;
      },
    );
    addTearDown(udp.close);
    // A screen's request fails before access is granted, in a zone that
    // holds its microtasks.
    final screen = _HeldZone();
    screen.zone.run(() {
      try {
        udp.send(_bulb, 38899, [1]);
      } on UdpNotSentException {
        // Refused: the renewal is what this test is about.
      }
    });
    granted = true;
    // The hub, in the engine's own zone, is answered with no restart.
    final reply = await udp
        .request(_bulb, 38899, [2], timeout: const Duration(milliseconds: 200))
        .timeout(const Duration(seconds: 2));
    expect(reply.bytes, [2]);
    expect(sockets.last.sent, [
      [2],
    ]);
  });

  test('a request the system refuses for want of local network access says '
      'so, and the device is not looked up again', () async {
    final udp = await UdpTransport.bind(
      binder: (port) async => _DartLikeSocket(40101, refuse: () => true),
    );
    addTearDown(udp.close);
    Object? failure;
    try {
      await udp.request(
        _bulb,
        38899,
        [9],
        timeout: const Duration(milliseconds: 20),
        retries: 1,
      );
    } catch (e) {
      failure = e;
    }
    expect(
      failure,
      isA<LocalNetworkRefusedException>().having(
        (e) => e.mayHaveMoved,
        'mayHaveMoved',
        isFalse,
      ),
    );
    expect(udp.localNetworkRefused, isTrue);
    expect(apiErrorOf(failure!).type, 'needs_local_network');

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
      throwsA(isA<LocalNetworkRefusedException>()),
    );
    expect(asked, isEmpty);
  });

  test('once access is granted the next request reaches the device, with '
      'the same transport', () async {
    var granted = false;
    final udp = await UdpTransport.bind(
      binder: (port) async =>
          _DartLikeSocket(40102, refuse: () => !granted, answer: _echo),
    );
    addTearDown(udp.close);
    await expectLater(
      udp.request(_bulb, 38899, [1], timeout: const Duration(milliseconds: 20)),
      throwsA(isA<LocalNetworkRefusedException>()),
    );
    granted = true;
    final reply = await udp.request(_bulb, 38899, [
      2,
    ], timeout: const Duration(milliseconds: 200));
    expect(reply.bytes, [2]);
    expect(udp.localNetworkRefused, isFalse);
  });
}
