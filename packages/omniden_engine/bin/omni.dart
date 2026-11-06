import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:omniden_engine/omniden_engine.dart';

Future<void> main(List<String> args) async {
  try {
    exitCode = await OmniCommandRunner().run(args);
  } on UsageException catch (e) {
    stderr.writeln(e);
    exitCode = 64;
  }
}
