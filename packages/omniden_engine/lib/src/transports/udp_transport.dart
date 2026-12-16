import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'packet_tap.dart';

class UdpDatagram {
  UdpDatagram(this.address, this.port, this.bytes);

  final InternetAddress address;
  final int port;
  final Uint8List bytes;

  String get text => utf8.decode(bytes, allowMalformed: true);
}

class TransportTimeoutException implements Exception {
  TransportTimeoutException(this.message, {this.mayHaveMoved = true});

  final String message;

  /// Whether the device may answer at another address, so looking it up
  /// again is worth it. A board known to be asleep has not moved.
  final bool mayHaveMoved;

  @override
  String toString() => 'TransportTimeoutException: $message';
}

/// What the engine says when the phone does not let Omni Den reach the
/// local network, for the app to ask for that access.
const localNetworkRefusedText =
    'the phone does not allow Omni Den on the local network';

/// A send the system refused because Omni Den may not use the local
/// network: Android 17 and later without the local network permission, iOS
/// without Local Network access. The device has not moved, so no address
/// healing follows, and the app asks for the access instead.
class LocalNetworkRefusedException extends TransportTimeoutException {
  LocalNetworkRefusedException(String to)
    : super(
        '$localNetworkRefusedText, so nothing reached $to',
        mayHaveMoved: false,
      );
}

/// Whether [e] is the system refusing Omni Den the local network rather
/// than a network fault. Android refuses with EPERM. iOS refuses a socket
/// with EHOSTUNREACH, which elsewhere is an ordinary unreachable host.
bool isLocalNetworkRefusal(Object e) {
  if (e is! SocketException) return false;
  return switch (e.osError?.errorCode) {
    1 || 13 => true,
    65 => Platform.isIOS,
    _ => false,
  };
}

/// The [SocketException] a discovery method throws when the system
/// refused every probe it sent, which [isLocalNetworkRefusal] knows.
SocketException localNetworkRefusal(String method) => SocketException(
  '$method: $localNetworkRefusedText',
  osError: const OSError('Operation not permitted', 1),
);

/// One bound UDP socket, owned for the transport's whole life.
///
/// The same socket sends commands, receives replies and receives pushed
/// state, so no call binds a throwaway socket.
///
/// Dart closes a datagram socket for good after the first error it
/// reports, a refused send included, and a closed socket then sends
/// nothing and hears nothing without saying so. On Android 17 every send
/// before the local network permission is granted is refused, so the
/// transport swaps in a fresh socket as soon as its socket is closed under
/// it, and the engine reaches the network once the permission is granted,
/// with no restart.
class UdpTransport {
  UdpTransport._(this._socket, this._tap, this._bind) : _zone = Zone.current {
    _attach(_socket);
  }

  /// Where the socket's listener and its renewals run: the zone the
  /// transport was bound in, never the zone of a caller whose send failed
  /// (a request from a screen, a test's fake clock), which could hold them
  /// back.
  final Zone _zone;

  void _attach(RawDatagramSocket socket) => _zone.run(() {
    socket.broadcastEnabled = true;
    socket.listen(
      (event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket.receive();
        if (datagram == null) return;
        final received = UdpDatagram(
          datagram.address,
          datagram.port,
          datagram.data,
        );
        _tap?.record(
          CapturedPacket(
            transport: 'udp',
            direction: PacketDirection.incoming,
            remote: '${datagram.address.address}:${datagram.port}',
            bytes: datagram.data,
          ),
        );
        _incoming.add(received);
      },
      onError: (Object e) {
        // A send the OS could not route (no network, no broadcast route,
        // no local network permission) comes back here. It is not a reply,
        // and Dart closes the socket after it.
        if (isLocalNetworkRefusal(e)) _refused = true;
        _lost(socket);
      },
      onDone: () => _lost(socket),
    );
  });

  /// [socket] was closed under the transport: renew it, unless it is an
  /// old one already swapped out or the transport is closing.
  void _lost(RawDatagramSocket socket) {
    if (_closed || _swapping || !identical(socket, _socket)) return;
    _renew().ignore();
  }

  /// Binds on all IPv4 interfaces. Port 0 picks a free port. [binder]
  /// replaces the real bind in tests.
  static Future<UdpTransport> bind({
    int port = 0,
    PacketTap? tap,
    Future<RawDatagramSocket> Function(int port)? binder,
  }) async {
    final bind = binder ?? _bindAnyIPv4;
    return UdpTransport._(await bind(port), tap, bind);
  }

  static Future<RawDatagramSocket> _bindAnyIPv4(int port) =>
      RawDatagramSocket.bind(InternetAddress.anyIPv4, port, reuseAddress: true);

  RawDatagramSocket _socket;
  final PacketTap? _tap;
  final Future<RawDatagramSocket> Function(int port) _bind;
  Future<void>? _renewing;
  bool _closed = false;
  bool _swapping = false;
  bool _refused = false;
  final _incoming = StreamController<UdpDatagram>.broadcast();

  int get localPort => _socket.port;

  Stream<UdpDatagram> get incoming => _incoming.stream;

  /// Whether the system refused the last send off this machine because
  /// Omni Den may not use the local network. A send that goes out clears
  /// it.
  bool get localNetworkRefused => _refused;

  void send(InternetAddress address, int port, List<int> bytes) {
    final sent = _socket.send(bytes, address, port);
    if (sent != bytes.length) {
      // A renewal that cannot bind fails the caller waiting on it
      // ([sendWhenReady]), never the isolate. The next send tries again.
      if (sent == 0 && bytes.isNotEmpty) _renew().ignore();
      throw UdpNotSentException(
        'sent $sent of ${bytes.length} bytes to ${address.address}:$port',
      );
    }
    if (!address.isLoopback) _refused = false;
    _tap?.record(
      CapturedPacket(
        transport: 'udp',
        direction: PacketDirection.outgoing,
        remote: '${address.address}:$port',
        bytes: Uint8List.fromList(bytes),
      ),
    );
  }

  /// Sends [bytes] as [send] does, and when nothing went out, renews the
  /// socket once and sends again.
  Future<void> sendWhenReady(
    InternetAddress address,
    int port,
    List<int> bytes,
  ) async {
    try {
      send(address, port, bytes);
    } on UdpNotSentException {
      await _renew();
      send(address, port, bytes);
    }
  }

  /// Swaps in a fresh socket on the same port, once however many callers
  /// ask at a time.
  Future<void> _renew() {
    if (_closed) return Future.value();
    if (_renewing case final running?) return running;
    final renewing = _zone.run(
      () => _swapSocket().whenComplete(() => _renewing = null),
    );
    return _renewing = renewing;
  }

  Future<void> _swapSocket() async {
    // Closing the old socket ends its stream, which must not start a
    // second renewal.
    _swapping = true;
    try {
      final old = _socket;
      final port = old.port;
      old.close();
      RawDatagramSocket fresh;
      try {
        fresh = await _bind(port);
      } on SocketException {
        fresh = await _bind(0);
      }
      if (_closed) {
        fresh.close();
        return;
      }
      _socket = fresh;
      _attach(fresh);
    } finally {
      _swapping = false;
    }
  }

  /// Sends [bytes] and waits for the first datagram back from the same
  /// address and port that [accept] (when given) agrees is the reply.
  /// Resends up to [retries] times, waiting [timeout] each time.
  Future<UdpDatagram> request(
    InternetAddress address,
    int port,
    List<int> bytes, {
    Duration timeout = const Duration(seconds: 1),
    int retries = 0,
    bool Function(UdpDatagram reply)? accept,
  }) async {
    final reply = Completer<UdpDatagram>();
    final subscription = incoming.listen((d) {
      if (!reply.isCompleted &&
          d.address == address &&
          d.port == port &&
          (accept == null || accept(d))) {
        reply.complete(d);
      }
    });
    SocketException? unsent;
    try {
      for (var attempt = 0; attempt <= retries; attempt++) {
        try {
          await sendWhenReady(address, port, bytes);
        } on SocketException catch (e) {
          // The system refuses a send to a host it cannot route to (macOS
          // says "Host is down" once a LAN host stops answering ARP), and
          // Dart reports that as 0 bytes sent. That is a device gone from
          // its address: a timeout, which address healing acts on.
          unsent = e;
          continue;
        }
        try {
          return await reply.future.timeout(timeout);
        } on TimeoutException {
          continue;
        }
      }
      if (unsent != null && _refused) {
        throw LocalNetworkRefusedException('${address.address}:$port');
      }
      final reason = unsent?.osError?.message ?? unsent?.message;
      throw TransportTimeoutException(
        'no reply from ${address.address}:$port after ${retries + 1} attempts'
        '${reason == null || reason.isEmpty ? '' : ' ($reason)'}',
      );
    } finally {
      await subscription.cancel();
    }
  }

  void close() {
    _closed = true;
    _socket.close();
    unawaited(_incoming.close());
  }
}

/// A UDP send the system did not take, or took only part of.
class UdpNotSentException extends SocketException {
  const UdpNotSentException(super.message);
}

/// The Wake-on-LAN magic packet: six 0xFF bytes, then the MAC 16 times.
Uint8List wakeOnLanPacket(String mac) {
  final hex = mac.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
  if (hex.length != 12) {
    throw ArgumentError.value(
      mac,
      'mac',
      'must be 6 bytes, for example AA:BB:CC:DD:EE:FF',
    );
  }
  final macBytes = [
    for (var i = 0; i < 12; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];
  return Uint8List.fromList([
    ...List.filled(6, 0xFF),
    for (var i = 0; i < 16; i++) ...macBytes,
  ]);
}

/// The subnet-directed broadcast address for [address]/[prefixLength],
/// for example 192.168.1.20/24 -> 192.168.1.255.
InternetAddress directedBroadcast(InternetAddress address, int prefixLength) {
  if (address.type != InternetAddressType.IPv4) {
    throw ArgumentError.value(address, 'address', 'must be IPv4');
  }
  if (prefixLength < 0 || prefixLength > 32) {
    throw RangeError.range(prefixLength, 0, 32, 'prefixLength');
  }
  final raw = address.rawAddress;
  final value = (raw[0] << 24) | (raw[1] << 16) | (raw[2] << 8) | raw[3];
  final hostMask = prefixLength == 32 ? 0 : (0xFFFFFFFF >> prefixLength);
  final broadcast = (value | hostMask) & 0xFFFFFFFF;
  return InternetAddress.fromRawAddress(
    Uint8List.fromList([
      (broadcast >> 24) & 0xFF,
      (broadcast >> 16) & 0xFF,
      (broadcast >> 8) & 0xFF,
      broadcast & 0xFF,
    ]),
  );
}

/// True for loopback, link-local and private (RFC 1918) IPv4 addresses, and
/// loopback, link-local and unique-local IPv6: the networks a home device
/// can be on. Device messages from anywhere else are ignored.
bool isLocalNetworkAddress(InternetAddress address) {
  if (address.isLoopback || address.isLinkLocal) return true;
  final b = address.rawAddress;
  if (address.type == InternetAddressType.IPv4) {
    return b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
        (b[0] == 192 && b[1] == 168);
  }
  return (b[0] & 0xFE) == 0xFC;
}
