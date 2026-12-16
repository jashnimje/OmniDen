import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The port a WiZ bulb answers on, which the built-in driver sends to.
const wizPort = 38899;

/// A colour and white WiZ bulb that answers the requests the WiZ driver
/// sends and keeps the pilot it was set to. The smoke suite runs it in its
/// own process on loopback, or on the computer running the emulator
/// (`dart run tool/smoke_bulb.dart`), where the emulator reaches it at
/// 10.0.2.2.
///
/// Besides the WiZ methods it answers `smokeReset`, which turns it off at
/// full brightness, so each test starts from the same bulb.
class FakeBulb {
  FakeBulb._(this._socket) {
    _socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final d = _socket.receive();
      if (d != null) _answer(d);
    });
  }

  /// Binds loopback only: nothing off this machine can reach it.
  static Future<FakeBulb> start({int port = 0}) async => FakeBulb._(
    await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, port),
  );

  final RawDatagramSocket _socket;

  /// The pilot the bulb is in now.
  final pilot = <String, Object?>{};

  int get port => _socket.port;

  void close() => _socket.close();

  void reset() => pilot
    ..clear()
    ..addAll({'state': false, 'dimming': 100});

  void _answer(Datagram d) {
    final Map<String, Object?> request;
    try {
      request = jsonDecode(utf8.decode(d.data)) as Map<String, Object?>;
    } on FormatException {
      return;
    }
    if (pilot.isEmpty) reset();
    final method = request['method'];
    final params = Map<String, Object?>.from(
      request['params'] as Map? ?? const {},
    );
    final result = switch (method) {
      'getPilot' => {...pilot},
      'getSystemConfig' => {
        'mac': 'a8bb50aabbcc',
        'moduleName': 'ESP01_SHRGB1C_31',
        'fwVersion': '1.25.0',
      },
      'getModelConfig' => {
        'cctRange': [2200, 2200, 6500, 6500],
        'minDimLevel': 10,
      },
      'setState' => _set(params),
      'setPilot' => _set({'state': true, ...params}),
      'smokeReset' => () {
        reset();
        return {'success': true};
      }(),
      _ => null,
    };
    final reply = result == null
        ? {
            'method': method,
            'error': {'code': -32601, 'message': 'Method not found'},
          }
        : {'method': method, 'result': result};
    _socket.send(utf8.encode(jsonEncode(reply)), d.address, d.port);
  }

  Map<String, Object?> _set(Map<String, Object?> params) {
    pilot.addAll(params);
    return {'success': true};
  }
}

/// Asks the bulb at [host]:[port] directly, as the engine would, so a test
/// reads what the bulb itself holds wherever it runs.
class BulbProbe {
  BulbProbe(this.host, this.port);

  final String host;
  final int port;

  Future<Map<String, Object?>> _ask(String method) async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final reply = Completer<Map<String, Object?>>();
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final d = socket.receive();
      if (d == null || reply.isCompleted) return;
      final json = jsonDecode(utf8.decode(d.data)) as Map<String, Object?>;
      reply.complete(Map<String, Object?>.from(json['result'] as Map));
    });
    try {
      for (var attempt = 0; attempt < 5 && !reply.isCompleted; attempt++) {
        socket.send(
          utf8.encode(jsonEncode({'method': method, 'params': {}})),
          InternetAddress(host),
          port,
        );
        await Future.any([
          reply.future,
          Future<void>.delayed(const Duration(milliseconds: 400)),
        ]);
      }
      if (!reply.isCompleted) {
        throw StateError('the bulb at $host:$port did not answer $method');
      }
      return await reply.future;
    } finally {
      socket.close();
    }
  }

  /// The pilot the bulb is in.
  Future<Map<String, Object?>> pilot() => _ask('getPilot');

  /// Turns it off at full brightness.
  Future<void> reset() => _ask('smokeReset');
}
