import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:omniden_engine/src/devices/adb/adb_key.dart';
import 'package:omniden_engine/src/devices/adb/adb_pairing.dart';
import 'package:omniden_engine/src/devices/adb/adb_tls.dart';
import 'package:test/test.dart';

/// What a broken pairing peer does once the client's first SPAKE2 packet
/// has arrived.
enum _Peer { closes, silent, wrongHeader, badSpake }

/// A TLS pairing port on loopback that takes the handshake and then
/// misbehaves as [peer] says, to drive each failure of [pairAdbDevice].
class _BrokenPairingPort {
  _BrokenPairingPort._(this._server, this.peer) {
    _server.listen(_serve);
  }

  static Future<_BrokenPairingPort> start(AdbHostKey key, _Peer peer) async {
    final context = SecurityContext()
      ..useCertificateChainBytes(
        utf8.encode(
          adbCertificatePem(key, subject: const [('2.5.4.3', 'phone')]),
        ),
      )
      ..usePrivateKeyBytes(utf8.encode(key.toPem()));
    return _BrokenPairingPort._(
      await SecureServerSocket.bind(InternetAddress.loopbackIPv4, 0, context),
      peer,
    );
  }

  final SecureServerSocket _server;
  final _Peer peer;
  final _held = <SecureSocket>[];
  final firstPacket = Completer<Uint8List>();

  int get port => _server.port;

  void _serve(SecureSocket socket) {
    _held.add(socket);
    final got = BytesBuilder();
    socket.listen(
      (data) {
        got.add(data);
        final bytes = got.toBytes();
        if (bytes.length < 6 || firstPacket.isCompleted) return;
        final length = ByteData.sublistView(bytes).getUint32(2);
        if (bytes.length < 6 + length) return;
        firstPacket.complete(Uint8List.fromList(bytes));
        switch (peer) {
          case _Peer.closes:
            socket.destroy();
          case _Peer.silent:
            break;
          case _Peer.wrongHeader:
            socket.add([9, 0, 0, 0, 0, 4, 1, 2, 3, 4]);
          case _Peer.badSpake:
            socket.add([1, 0, 0, 0, 0, 16, ...List.filled(16, 0xff)]);
        }
      },
      onError: (_) {},
      cancelOnError: true,
    );
  }

  Future<void> close() async {
    for (final s in _held) {
      s.destroy();
    }
    await _server.close();
  }
}

void main() {
  late AdbHostKey hostKey;
  late AdbHostKey phoneKey;

  setUpAll(() {
    hostKey = AdbHostKey.generateSync();
    phoneKey = AdbHostKey.generateSync();
  });

  Future<AdbPairingFailedException> failure(
    int port, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final error = await pairAdbDevice(
      host: '127.0.0.1',
      port: port,
      code: '135790',
      key: hostKey,
      keyName: 'omniden@test',
      timeout: timeout,
    ).then<Object?>((_) => null, onError: (Object e) => e);
    expect(error, isA<AdbPairingFailedException>());
    final e = error! as AdbPairingFailedException;
    expect('$e', isNot(contains('135790')), reason: 'the code stays secret');
    return e;
  }

  test('a port that does not speak TLS fails the handshake', () async {
    final plain = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    plain.listen((s) {
      s.add(utf8.encode('HTTP/1.0 400 Bad Request\r\n\r\n'));
      s.destroy();
    });
    final e = await failure(plain.port);
    expect(e.failure, AdbPairingFailure.tls);
    await plain.close();
  });

  test(
    'the client sends a SPAKE2 packet first, in the pairing framing',
    () async {
      final port = await _BrokenPairingPort.start(phoneKey, _Peer.closes);
      await failure(port.port);
      final packet = await port.firstPacket.future.timeout(
        const Duration(seconds: 5),
      );
      expect(packet[0], 1, reason: 'header version');
      expect(packet[1], 0, reason: 'SPAKE2 message type');
      expect(
        ByteData.sublistView(packet).getUint32(2),
        packet.length - 6,
        reason: 'length covers the payload',
      );
      await port.close();
    },
  );

  test('a phone that hangs up after the first message reads as a wrong '
      'code', () async {
    final port = await _BrokenPairingPort.start(phoneKey, _Peer.closes);
    final e = await failure(port.port);
    expect(e.failure, AdbPairingFailure.wrongCode);
    await port.close();
  });

  test('a phone that goes quiet mid-pairing times out within the '
      'deadline', () async {
    final port = await _BrokenPairingPort.start(phoneKey, _Peer.silent);
    final watch = Stopwatch()..start();
    final e = await failure(
      port.port,
      timeout: const Duration(milliseconds: 1500),
    );
    expect(e.failure, AdbPairingFailure.timeout);
    expect(watch.elapsed, lessThan(const Duration(seconds: 4)));
    await port.close();
  });

  test('a reply with the wrong header is a protocol failure', () async {
    final port = await _BrokenPairingPort.start(phoneKey, _Peer.wrongHeader);
    final e = await failure(port.port);
    expect(e.failure, AdbPairingFailure.protocol);
    expect(e.message, contains('unexpected pairing packet'));
    await port.close();
  });

  test('a SPAKE2 reply that is not a valid message is a protocol '
      'failure', () async {
    final port = await _BrokenPairingPort.start(phoneKey, _Peer.badSpake);
    final e = await failure(port.port);
    expect(e.failure, AdbPairingFailure.protocol);
    await port.close();
  });
}
