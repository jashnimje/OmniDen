import 'dart:async';
import 'dart:io';

import 'package:omniden_engine/src/transports/udp_transport.dart';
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
    _events.close();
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
}
