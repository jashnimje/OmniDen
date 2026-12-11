import 'package:flutter/services.dart';

import 'permissions.dart';

/// Current state of the background BLE proximity beacon used for walk-up
/// Auto-Home with `omniden_presence` nodes.
class BleBeaconStatus {
  const BleBeaconStatus({
    required this.enabled,
    required this.allowed,
    required this.supported,
    required this.bluetoothOn,
    required this.advertising,
  });

  final bool enabled;
  final bool allowed;
  final bool supported;
  final bool bluetoothOn;
  final bool advertising;

  static BleBeaconStatus? fromMap(Map<Object?, Object?>? map) {
    if (map == null) return null;
    return BleBeaconStatus(
      enabled: map['enabled'] == true,
      allowed: map['allowed'] == true,
      supported: map['supported'] == true,
      bluetoothOn: map['bluetoothOn'] == true,
      advertising: map['advertising'] == true,
    );
  }
}

/// Controls [BleAdvertiserBridge] over `omniden/ble_beacon`.
class BleBeacon {
  const BleBeacon([
    this._channel = const MethodChannel(channelName),
    this._permissions = const Permissions(),
  ]);

  static const channelName = 'omniden/ble_beacon';

  final MethodChannel _channel;
  final Permissions _permissions;

  Future<BleBeaconStatus?> status() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>('status');
      return BleBeaconStatus.fromMap(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<BleBeaconStatus?> setEnabled(bool enabled) async {
    if (enabled) {
      await _permissions.askForBluetoothAdvertise();
    }
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'setEnabled',
        {'enabled': enabled},
      );
      return BleBeaconStatus.fromMap(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
