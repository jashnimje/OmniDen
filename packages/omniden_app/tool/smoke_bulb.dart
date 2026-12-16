import 'dart:io';

import '../integration_test/fake_bulb.dart';

/// The smoke suite's bulb on this computer, for an Android emulator to
/// reach at 10.0.2.2. It binds loopback only, on the WiZ port unless given
/// another, and runs until stopped:
///
///   dart run tool/smoke_bulb.dart [port]
///
/// Then run the suite with
/// `--dart-define=OMNI_SMOKE_BULB=10.0.2.2:<port>`.
Future<void> main(List<String> args) async {
  final port = args.isEmpty ? wizPort : int.parse(args.single);
  final bulb = await FakeBulb.start(port: port);
  stdout.writeln('smoke bulb on 127.0.0.1:${bulb.port}');
  await ProcessSignal.sigterm.watch().first.then((_) => bulb.close());
}
