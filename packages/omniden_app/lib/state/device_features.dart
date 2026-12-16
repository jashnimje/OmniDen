import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omniden_engine/omniden_engine.dart' show AppPlatform;

/// What this device does besides running the engine. The Android app has
/// all of it through its Kotlin bridges. iOS and the desktop run the engine
/// inside the app while it is open, or use a hub, so they have the parts
/// their platform allows, and the screens hide what would only fail there.
class DeviceFeatures {
  const DeviceFeatures({
    required this.backgroundService,
    required this.phoneThing,
    required this.nfc,
    required this.usbBoards,
    required this.hubMode,
    required this.shake,
  });

  /// The foreground service that keeps automations running with the app
  /// closed, and Phone setup, which looks after its permissions and the
  /// battery saver.
  final bool backgroundService;

  /// This phone as a thing in rules: its triggers (apps, notifications,
  /// Bluetooth, the screen, charging, calls and more) and its actions.
  final bool phoneThing;

  /// Reading and writing NFC tags.
  final bool nfc;

  /// Boards plugged in over USB, and writing firmware to them.
  final bool usbBoards;

  /// Handing the home to a hub computer, which restarts the service as a
  /// client of the hub.
  final bool hubMode;

  /// Shaking the phone to run a scene.
  final bool shake;

  static const android = DeviceFeatures(
    backgroundService: true,
    phoneThing: true,
    nfc: true,
    usbBoards: true,
    hubMode: true,
    shake: true,
  );

  /// A device that runs the engine in the app and has none of the extras.
  static const inApp = DeviceFeatures(
    backgroundService: false,
    phoneThing: false,
    nfc: false,
    usbBoards: false,
    hubMode: false,
    shake: false,
  );

  /// An iOS phone: its NFC reader, and a hub it can be the screen of.
  static const ios = DeviceFeatures(
    backgroundService: false,
    phoneThing: false,
    nfc: true,
    usbBoards: false,
    hubMode: true,
    shake: false,
  );

  /// A Mac or a Linux computer: its own USB serial ports, and a hub.
  static const desktopWithSerial = DeviceFeatures(
    backgroundService: false,
    phoneThing: false,
    nfc: false,
    usbBoards: true,
    hubMode: true,
    shake: false,
  );

  /// A Windows computer: a hub, and no serial ports yet.
  static const windows = DeviceFeatures(
    backgroundService: false,
    phoneThing: false,
    nfc: false,
    usbBoards: false,
    hubMode: true,
    shake: false,
  );

  /// What [platform] has. In hub mode ([hub]) the boards plugged into the
  /// hub are this device's too, so every platform flashes and reads them.
  /// `platform_parity.dart` in the engine is the matrix these follow, and a
  /// test holds the two together.
  static DeviceFeatures forPlatform(AppPlatform platform, {bool hub = false}) {
    final base = switch (platform) {
      AppPlatform.android => android,
      AppPlatform.ios => ios,
      AppPlatform.macos || AppPlatform.linux => desktopWithSerial,
      AppPlatform.windows => windows,
    };
    if (!hub || base.usbBoards) return base;
    return DeviceFeatures(
      backgroundService: base.backgroundService,
      phoneThing: base.phoneThing,
      nfc: base.nfc,
      usbBoards: true,
      hubMode: base.hubMode,
      shake: base.shake,
    );
  }

  /// The features of the device the app runs on.
  static DeviceFeatures get current => forPlatform(
    AppPlatform.fromOperatingSystem(Platform.operatingSystem) ??
        AppPlatform.linux,
  );
}

/// Android's by default, so tests see every screen. `main` sets the
/// device's own.
final deviceFeaturesProvider = Provider<DeviceFeatures>(
  (ref) => DeviceFeatures.android,
);
