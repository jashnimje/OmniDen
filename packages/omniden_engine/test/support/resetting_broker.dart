import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// The MQTT packet a [ResettingBroker] resets the connection on.
enum ResetOn { connect, subscribe, publish }

/// A broker on loopback that resets the connection (a TCP RST, not a
/// polite close) the moment a client sends the packet [on] names. Before
/// that it answers CONNECT and SUBSCRIBE as a broker would, so a client
/// gets as far as that packet. Every reset sets [resets] going up.
class ResettingBroker {
  ResettingBroker._(this._server, this.on) {
    _server.listen(_accept);
  }

  static Future<ResettingBroker> start(ResetOn on) async => ResettingBroker._(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    on,
  );

  final ServerSocket _server;

  /// The packet that gets the connection reset.
  ResetOn on;
  final _sockets = <Socket>[];
  var resets = 0;

  int get port => _server.port;

  /// MQTT packet types, the high four bits of the first byte.
  static const _connect = 1;
  static const _publish = 3;
  static const _subscribe = 8;
  static const _pingreq = 12;

  void _accept(Socket socket) {
    _sockets.add(socket);
    socket.listen(
      (data) => _read(socket, Uint8List.fromList(data)),
      onError: (Object _) {},
      onDone: () => _sockets.remove(socket),
    );
    // The client may write after the reset: its errors are its own.
    unawaited(socket.done.catchError((Object _) {}));
  }

  void _read(Socket socket, Uint8List bytes) {
    var i = 0;
    while (i + 1 < bytes.length) {
      final type = bytes[i] >> 4;
      var length = 0;
      var multiplier = 1;
      var j = i + 1;
      while (j < bytes.length) {
        final b = bytes[j++];
        length += (b & 0x7F) * multiplier;
        if (b & 0x80 == 0) break;
        multiplier *= 128;
      }
      final body = j + length <= bytes.length
          ? bytes.sublist(j, j + length)
          : Uint8List(0);
      if (_resets(type)) {
        _reset(socket);
        return;
      }
      switch (type) {
        case _connect:
          _send(socket, const [0x20, 2, 0, 0]);
        case _subscribe when body.length >= 2:
          _send(socket, [0x90, 3, body[0], body[1], 0]);
        case _pingreq:
          _send(socket, const [0xD0, 0]);
      }
      i = j + length;
    }
  }

  bool _resets(int type) => switch (on) {
    ResetOn.connect => type == _connect,
    ResetOn.subscribe => type == _subscribe,
    ResetOn.publish => type == _publish,
  };

  static void _send(Socket socket, List<int> bytes) {
    try {
      socket.add(bytes);
    } on Object {
      // Gone already.
    }
  }

  /// SO_LINGER on with a zero timeout, then close: the kernel sends RST.
  void _reset(Socket socket) {
    resets++;
    final linger = Uint8List(8)
      ..buffer.asByteData().setInt32(0, 1, Endian.host)
      ..buffer.asByteData().setInt32(4, 0, Endian.host);
    socket.setRawOption(
      RawSocketOption(RawSocketOption.levelSocket, _soLinger, linger),
    );
    socket.destroy();
    _sockets.remove(socket);
  }

  static int get _soLinger =>
      Platform.isLinux || Platform.isAndroid ? 13 : 0x0080;

  Future<void> close() async {
    for (final s in [..._sockets]) {
      s.destroy();
    }
    await _server.close();
  }
}
