import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:path_provider/path_provider.dart';

import '../api/engine_client.dart';
import '../startup.dart';
import '../state/device_features.dart';
import 'apple_widgets.dart';
import 'hub_connection.dart';
import 'hub_engine_client.dart';
import 'hub_handback.dart';
import 'hub_settings.dart';
import 'linux_notices.dart';
import 'notifier.dart';
import 'notify_answers.dart';
import 'place_geofences.dart';
import 'ssh_hub_connection.dart';

/// Something the runtime starts beside the engine and stops with it.
abstract interface class RuntimePart {
  Future<void> stop();
}

/// iOS and the desktop have no background service, so the home opens in
/// the app's own isolate while the app is open and stops with it: the
/// engine itself, or in hub mode a client of the hub computer with no
/// database on this device, the way the Android service does it. Its home
/// is the app's own, apart from the CLI's `~/.omniden`.
///
/// [restart] closes what is open and asks the [Launcher] to open it again,
/// which is how switching between this device and a hub takes effect.
class InAppRuntime {
  InAppRuntime({
    required this.platform,
    required this._mode,
    required this._openPhone,
    required this._openHub,
    List<RuntimePart> Function(Started started, {required bool hub})? parts,
  }) : _parts = parts ?? _noParts;

  /// The runtime of this device: secrets in its keystore or keychain, the
  /// home under the app's support folder, and the parts its platform has.
  factory InAppRuntime.platform() {
    final store = HubSettingsStore(SecureStorageSecretStore());
    final platform =
        AppPlatform.fromOperatingSystem(Platform.operatingSystem) ??
        AppPlatform.linux;
    return InAppRuntime(
      platform: platform,
      mode: store.mode,
      openPhone: _openPhoneEngine,
      openHub: () => openInAppHub(store, home: _inAppHome),
      parts: (started, {required hub}) =>
          platformParts(platform, started.client, hub: hub),
    );
  }

  final AppPlatform platform;
  final Future<HomeMode> Function() _mode;
  final Future<Started> Function() _openPhone;
  final Future<Started> Function() _openHub;
  final List<RuntimePart> Function(Started started, {required bool hub}) _parts;

  static List<RuntimePart> _noParts(Started _, {required bool hub}) => const [];

  Started? _started;
  var _running = <RuntimePart>[];
  var _hub = false;
  final _restarts = StreamController<void>.broadcast();

  /// Fires when [restart] closed the home and it should open again.
  Stream<void> get restarts => _restarts.stream;

  /// Whether the open home is a hub's.
  bool get hubMode => _hub;

  /// What this device can do with the home now open.
  DeviceFeatures get features =>
      DeviceFeatures.forPlatform(platform, hub: _hub);

  /// Opens the home the user chose, closing one still open first, and
  /// starts the parts beside it.
  Future<Started> open() async {
    await close();
    final hub = await _mode() == HomeMode.hub;
    final started = hub ? await _openHub() : await _openPhone();
    _started = started;
    _hub = hub;
    _running = _parts(started, hub: hub);
    return started;
  }

  /// Closes the open home and has the launcher open it again.
  Future<void> restart() async {
    await close();
    _restarts.add(null);
  }

  /// Stops the parts, then the engine or the hub link.
  Future<void> close() async {
    final started = _started;
    _started = null;
    final parts = _running;
    _running = [];
    for (final part in parts.reversed) {
      try {
        await part.stop();
      } on Object catch (e) {
        debugPrint('Omni Den part did not stop: $e');
      }
    }
    switch (started?.client) {
      case final InProcessEngineClient client:
        await client.engine.close();
      case final HubEngineClient client:
        await client.close();
    }
  }
}

Future<Directory> _inAppHome() async {
  final support = await getApplicationSupportDirectory();
  return Directory('${support.path}/omniden');
}

Future<Started> _openPhoneEngine() async {
  final home = await _inAppHome();
  final started = await startEngine(
    home: home,
    secrets: SecureStorageSecretStore(),
    tap: PacketTap(),
  );
  // The home the hub handed back when this device left hub mode.
  await takeBackHubHome(started.client, home);
  return started;
}

/// Hub mode in the app: no engine and no database here. Every command goes
/// to the hub over SSH, with the last answers kept for when it is out of
/// reach.
Future<Started> openInAppHub(
  HubSettingsStore store, {
  required Future<Directory> Function() home,
  HubConnector Function(HubSettings settings)? connect,
}) async {
  final settings = await store.settings();
  if (settings == null) {
    throw StateError(
      'Hub mode is on but no hub is set. Open Settings, Home runs on.',
    );
  }
  final lastKnown = HubLastKnown(await home());
  final client = HubEngineClient(
    settings: settings,
    connect:
        connect?.call(settings) ??
        () => sshHubSession(
          settings: settings,
          secrets: SecureStorageSecretStore(),
          privateKeySecret: HubSettingsStore.privateKeyKey,
        ),
    lastKnown: await lastKnown.read(),
    remember: lastKnown.write,
  );
  unawaited(client.start());
  return (client: client as EngineClient, hubError: null);
}

/// The parts [platform] starts beside its home: the places' areas on iOS,
/// the widgets on iOS and macOS, and the notifications from automations
/// wherever this device can show them. In hub mode the notices are only
/// those for this device's person, or for no one.
List<RuntimePart> platformParts(
  AppPlatform platform,
  EngineClient client, {
  required bool hub,
}) {
  final parts = <RuntimePart>[];
  if (platform == AppPlatform.ios) {
    parts.add(_Part(PlaceGeofences(client)..start(), (g) => g.stop()));
  }
  if (platform == AppPlatform.ios || platform == AppPlatform.macos) {
    if (AppleWidgets.startOnApple(client) case final widgets?) {
      parts.add(_Part(widgets, (w) => w.stop()));
    }
  }
  final shows = hub && client is HubEngineClient
      ? client.showsOnThisPhone
      : null;
  switch (platform) {
    case AppPlatform.ios || AppPlatform.macos:
      final notifier = AutomationNotifier(client, shows: shows);
      unawaited(notifier.start());
      parts
        ..add(_Part(notifier, (n) => n.stop()))
        ..add(_Part(NotifyAnswers(client)..start(), (a) => a.stop()));
    case AppPlatform.linux:
      final notices = LinuxNotices(client);
      final notifier = AutomationNotifier(
        client,
        shows: shows,
        post: notices.post,
        postAsk: notices.ask,
        cancel: notices.cancel,
      );
      unawaited(notifier.start());
      parts.add(_Part(notifier, (n) => n.stop()));
    case AppPlatform.android || AppPlatform.windows:
      break;
  }
  return parts;
}

class _Part<T> implements RuntimePart {
  _Part(this._value, this._stop);

  final T _value;
  final Future<void> Function(T) _stop;

  @override
  Future<void> stop() => _stop(_value);
}

/// Opens the in-app home: the entry point `main` hands the [Launcher].
Future<Started> openInAppEngine() => InAppRuntime.platform().open();
