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

/// One bound UDP socket, owned for the transport's whole life.
///
/// The same socket sends commands, receives replies and receives pushed
/// state, so no call binds a throwaway socket.
class UdpTransport {
  UdpTransport._(this._socket, this._tap, this._bind) {
    _attach(_socket);
  }

  void _attach(RawDatagramSocket socket) {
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
      onError: (Object _) {
        // A send the OS could not route (no network, no broadcast route)
        // comes back here on some systems. It is not a reply: ignore it.
      },
    );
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
  final _incoming = StreamController<UdpDatagram>.broadcast();

  int get localPort => _socket.port;

  Stream<UdpDatagram> get incoming => _incoming.stream;

  void send(InternetAddress address, int port, List<int> bytes) {
    final sent = _socket.send(bytes, address, port);
    if (sent != bytes.length) {
      if (sent == 0 && bytes.isNotEmpty) unawaited(_renew());
      throw UdpNotSentException(
        'sent $sent of ${bytes.length} bytes to ${address.address}:$port',
      );
    }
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

  /// A socket opened before the system let the app reach the local
  /// network (Android asks for it during onboarding) sends nothing for its
  /// whole life. This swaps in a fresh one on the same port.
  Future<void> _renew() => _renewing ??= () async {
    try {
      if (_closed) return;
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
      _renewing = null;
    }
  }();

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
    try {
      for (var attempt = 0; attempt <= retries; attempt++) {
        await sendWhenReady(address, port, bytes);
        try {
          return await reply.future.timeout(timeout);
        } on TimeoutException {
          continue;
        }
      }
      throw TransportTimeoutException(
        'no reply from ${address.address}:$port after ${retries + 1} attempts',
      );
    } finally {
      await subscription.cancel();
    }
  }

  void close() {
    _closed = true;
    _socket.close();
    _incoming.close();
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
