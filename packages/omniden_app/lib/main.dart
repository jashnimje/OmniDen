import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'nfc/nfc.dart';
import 'service/foreground_runtime.dart';
import 'service/in_app_runtime.dart';
import 'service/permissions.dart';
import 'service/phone_files.dart';
import 'service/pico_drive.dart';
import 'startup.dart';
import 'state/device_features.dart';
import 'state/hub_mode.dart' show homeRestartProvider;
import 'state/providers.dart';

export 'ui/app.dart' show OmniDenApp;

/// On Android the engine runs in a foreground service, so flows keep firing
/// with the screen off and after the app is swiped away. The UI only
/// connects to it. Elsewhere the home opens in the app while it is open:
/// the engine itself, or a hub computer's, which keeps it running.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (!Platform.isAndroid) {
    final runtime = InAppRuntime.platform();
    runApp(
      Launcher(
        start: runtime.open,
        restarts: runtime.restarts,
        startFailed: Launcher.inAppStartFailed,
        platform: [
          deviceFeaturesProvider.overrideWith((ref) => runtime.features),
          homeRestartProvider.overrideWithValue(runtime.restart),
          phoneFilesProvider.overrideWithValue(const PluginPhoneFiles()),
          // The iOS phone's reader, in a session the system shows when the
          // person taps Scan a tag. Tags held to it with the app closed
          // reach no app on iOS.
          if (Platform.isIOS)
            nfcAdapterProvider.overrideWithValue(IosNfcAdapter()),
        ],
      ),
    );
    return;
  }
  FlutterForegroundTask.initCommunicationPort();
  final intents = PlatformNfcIntents();
  runApp(
    Launcher(
      start: () => connectToService(
        control: const ForegroundServiceControl(),
        link: ForegroundTaskLink.new,
      ),
      serviceRunning: () => const ForegroundServiceControl().isRunning,
      platform: [
        nfcAdapterProvider.overrideWithValue(IosNfcAdapter()),
        nfcIntentsProvider.overrideWithValue(intents),
        phoneFilesProvider.overrideWithValue(const PluginPhoneFiles()),
        picoDriveProvider.overrideWithValue(const ChannelPicoDrive()),
        wifiNamePermissionProvider.overrideWithValue(
          const Permissions().askForWifiName,
        ),
      ],
    ),
  );
}
