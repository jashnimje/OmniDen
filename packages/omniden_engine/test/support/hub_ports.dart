import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';

/// Starts [engine]'s hub listening for board hellos on a free loopback
/// port, with no WiZ listener, and returns the port.
///
/// A port found free by binding and closing it can be taken by another
/// test file running at the same time before the hub binds it, which the
/// hub answers as `unavailable`. That one is tried again on a new port.
Future<int> startHubOnFreeHelloPort(OmniEngine engine) async {
  for (var attempt = 1; ; attempt++) {
    final probe = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    probe.close();
    try {
      await engine.startHub(wizListenPort: 0, boardHelloPort: port);
      return port;
    } on ApiError catch (e) {
      if (e.type != 'unavailable' || attempt == 5) rethrow;
    }
  }
}
