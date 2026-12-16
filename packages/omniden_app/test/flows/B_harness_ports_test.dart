// ignore_for_file: file_names
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_engine/omniden_engine.dart';

import 'B_harness.dart';

/// The flow harness starts the hub on ports no other test holds: a port
/// taken between being seen free and being bound is swapped for another.
void main() {
  test(
    'a hello port taken before the hub binds it is swapped for another',
    () async {
      final dir = await Directory.systemTemp.createTemp('omni_flow_ports');
      final engine = await OmniEngine.open(
        home: dir,
        secrets: InMemorySecretStore(),
        discoveryTargets: () async => const [],
        latestRelease: () async => null,
      );
      // Another test holds the first port handed out. It holds it alone:
      // on Linux two sockets that both allow reuse can share a UDP port,
      // so a shared hold would not stop the hub binding it.
      final taken = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: false,
      );
      var asked = 0;
      try {
        await startHubOnFreePorts(
          engine,
          freePort: () async => asked++ == 0 ? taken.port : freeUdpPort(),
        );
        expect(asked, 2);
        expect(
          (await engine.handle('engine.status', {}))['hubRunning'],
          isTrue,
        );
      } finally {
        taken.close();
        await engine.close();
        await dir.delete(recursive: true);
      }
    },
  );
}
