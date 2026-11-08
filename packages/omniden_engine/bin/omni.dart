import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';

Future<void> main(List<String> args) async {
  exitCode = await runOmni(args);
}
