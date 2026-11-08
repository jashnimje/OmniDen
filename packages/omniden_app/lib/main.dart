import 'dart:io';

import 'package:flutter/material.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:path_provider/path_provider.dart';

import 'api/engine_client.dart';
import 'startup.dart';

export 'ui/home.dart' show OmniDenApp;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    Launcher(
      start: () async {
        final support = await getApplicationSupportDirectory();
        return startEngine(
          home: Directory('${support.path}/omniden'),
          secrets: SecureStorageSecretStore(),
          tap: PacketTap(),
        );
      },
    ),
  );
}
