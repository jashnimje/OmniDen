import '../../api/plain_error.dart';

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:omniden_engine/omniden_engine.dart' show tvKeyCodes;

import '../../api/engine_client.dart';
import '../../api/tv_calls.dart';
import '../../state/providers.dart';
import 'tv_widgets.dart' show appNameOf;

/// The engine's name for each Android key code, the first its catalog
/// gives, so a key goes over the remote protocol by the name it takes.
final Map<int, String> engineKeyNames = () {
  final names = <int, String>{};
  for (final MapEntry(:key, :value) in tvKeyCodes.entries) {
    names.putIfAbsent(value, () => key);
  }
  return names;
}();

/// An app the TV can open, for the remote's app row.
typedef LaunchableApp = ({String package, String? label});

/// One open TV control centre: the TV's live state, its key catalog and
/// the progress of whatever transfer runs, shared by the header and every
/// tab. Engine errors from user actions show as snackbars.
///
/// An Android TV has up to two routes. ADB needs developer mode and does
/// everything. The remote protocol is paired with the code the TV shows and
/// needs no developer mode, but only takes keys, typing, apps and power.
/// Each action takes the remote when it is paired and ADB for the rest.
class TvController extends ChangeNotifier {
  TvController({
    required this.client,
    required this.id,
    required this.poll,
    this.isPhone = false,
    Json? device,
  }) {
    if (device != null) _readRoutes(device);
  }

  final EngineClient client;
  final String id;
  final Duration poll;

  /// Whether this is another phone rather than a TV, which changes the
  /// words, the keys and the tabs.
  final bool isPhone;

  /// What the page calls the device in its messages.
  String get noun => isPhone ? 'phone' : 'TV';

  /// Whether the TV takes ADB. A TV added by the code it shows does not,
  /// until network debugging is set up on it.
  var adb = true;

  /// Whether the TV's remote protocol is paired: the only route of a TV
  /// added by its code, a second route of one over ADB.
  var remote = false;

  /// The TV no longer trusts this phone, though it answers.
  var remoteLost = false;

  /// Keys, typing, power and apps go over the remote protocol: always on a
  /// TV with no ADB, and on one over ADB once its remote is paired.
  bool get viaRemote => !isPhone && (remote || !adb);

  /// A TV over ADB whose remote could be paired too.
  bool get remotePairable => !isPhone && adb && !remote;

  /// Only ADB sets the volume to a level. The remote steps it.
  bool get setsVolume => adb;

  /// The TV takes nothing until it is paired: a TV added by its code
  /// that is not paired, or no longer trusts this phone.
  bool get unpaired => !adb && needsPairing;

  /// Takes the routes from the device as device.list gives it, so the page
  /// follows a TV that gained ADB or a paired remote.
  void updateDevice(Json device) {
    final before = (adb, remote, remoteLost, needsPairing);
    _readRoutes(device);
    if (before != (adb, remote, remoteLost, needsPairing)) {
      if (!before.$1 && adb) unawaited(_loadKeys());
      _changed();
    }
  }

  void _readRoutes(Json device) {
    if (isPhone) return;
    adb = TvCalls.takesAdb(device);
    final paired = RemoteCalls.pairedOf(device);
    remoteLost = RemoteCalls.lostOf(device);
    // A TV added by its code has the remote as its route, unless the
    // engine says it is not paired.
    remote = adb ? paired == true : paired != false;
    if (!adb) needsPairing = paired == false;
  }

  TvState state = const TvState();

  /// Why the TV did not answer the last state read, or null when it did.
  String? offline;
  var loaded = false;
  List<TvKeyGroup> keyGroups = const [];
  TvProgress? progress;

  /// The file the running transfer is on, for its progress card.
  String? progressName;

  /// Labels by package, filled once the Apps tab has listed them, so the
  /// header can name the focused app.
  final appLabels = <String, String>{};

  /// What the app in front is called, or null when none is.
  String? get appName => switch (state.app) {
    final String app => appNameOf(app, label: appLabels[app]),
    null => null,
  };

  Timer? _timer;
  StreamSubscription<Json>? _events;
  var _disposed = false;

  void start() {
    unawaited(refresh());
    if (adb) unawaited(_loadKeys());
    _resume();
    _events = client.events.listen(_onEvent);
    // No reads while the app is in the background: the hub keeps its own
    // poll, and this one only feeds the screen.
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _timer?.cancel();
        _timer = null;
      },
      onShow: () {
        if (_disposed || _timer != null) return;
        unawaited(refresh());
        _resume();
      },
    );
  }

  void _resume() => _timer = Timer.periodic(poll, (_) => unawaited(refresh()));

  AppLifecycleListener? _lifecycle;

  /// A read in flight, so a slow TV never gets several at once.
  var _reading = false;

  /// Bumped by each change the user makes, so a read that started before it
  /// cannot put the old value back.
  var _generation = 0;

  /// The TV is reachable but has not allowed this phone's key, or, for a
  /// TV added by its code, is not paired.
  var needsPairing = false;

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_events?.cancel());
    _lifecycle?.dispose();
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// The Apps tab learned labels, so the header can name the app in front.
  void labelsChanged() => _changed();

  /// What to do once a TV or phone over ADB stopped letting Omni Den in.
  String get _letInAgain => isPhone
      ? 'The phone has not let Omni Den in yet. Add it again from Add, '
            'Another phone, with a new pairing code.'
      : 'The TV has not let Omni Den in yet. Tap Pair again, then '
            'choose Allow on the TV.';

  /// Reads the state without a snackbar, since it runs every few seconds.
  ///
  /// It never starts pairing: a read every few seconds would put "Allow USB
  /// debugging?" on the TV again each time it is dismissed. Pairing is the
  /// page's Pair button.
  Future<void> refresh() async {
    if (_reading) return;
    _reading = true;
    final generation = _generation;
    final Json result;
    try {
      // ADB reads the most (what plays, the volume's top); a TV with only
      // its remote reads what the remote says.
      result = await client.call(
        adb ? TvCalls.state : RemoteCalls.state,
        adb ? TvCalls.readArgs(id) : TvCalls.idArgs(id),
      );
    } finally {
      _reading = false;
    }
    if (_disposed || generation != _generation) return;
    loaded = true;
    needsPairing = false;
    if (!adb && RemoteCalls.needsPairing(result)) {
      // It answered on its remote port: it is on, and pairing is the way
      // back, never "not answering".
      needsPairing = true;
      remote = false;
      offline = null;
    } else if (result['ok'] == true) {
      if (!adb) remote = true;
      state = TvCalls.stateOf(result);
      offline = result['reachable'] == false
          ? '${result['message'] ?? 'The $noun did not answer.'}'
          : null;
    } else if ((result['error'] as Map?)?['type'] == 'needs_user') {
      needsPairing = true;
      offline = _letInAgain;
    } else {
      offline = errorMessage(result);
    }
    _changed();
  }

  Future<void> _loadKeys() async {
    if (!adb) return;
    final result = await client.call(TvCalls.keys, TvCalls.idArgs(id));
    if (_disposed || result['ok'] != true) return;
    keyGroups = TvCalls.keyGroupsOf(result);
    _changed();
  }

  /// The catalog key with [keycode], when the catalog has one.
  TvKey? catalogKey(int keycode) {
    for (final g in keyGroups) {
      for (final k in g.keys) {
        if (k.keycode == keycode) return k;
      }
    }
    return null;
  }

  Future<Json> call(String command, Json args) =>
      callClient(client, command, args);

  /// The name `remote.key` takes for [keycode]: the TV's catalog, else the
  /// engine's, else the code itself, which the engine also takes.
  String keyName(int keycode) =>
      catalogKey(keycode)?.key ?? engineKeyNames[keycode] ?? '$keycode';

  Future<bool> key(int keycode, {bool longPress = false, int repeat = 1}) =>
      sendKey(
        name: viaRemote ? keyName(keycode) : catalogKey(keycode)?.key,
        keycode: keycode,
        longPress: longPress,
        repeat: repeat,
      );

  Future<bool> sendKey({
    String? name,
    int? keycode,
    bool longPress = false,
    int repeat = 1,
  }) async {
    if (viaRemote) {
      final key = name ?? keyName(keycode!);
      // The remote presses one key a call.
      for (var i = 0; i < repeat.clamp(1, TvCalls.maxRepeat); i++) {
        final result = await call(
          RemoteCalls.key,
          RemoteCalls.keyArgs(id, key, longPress: longPress),
        );
        if (result['ok'] != true) return false;
      }
      return true;
    }
    final result = await call(
      TvCalls.key,
      TvCalls.keyArgs(
        id,
        name: name,
        keycode: keycode,
        longPress: longPress,
        repeat: repeat,
      ),
    );
    return result['ok'] == true;
  }

  /// Types [text] into the box in focus on the TV, in any language. The
  /// engine picks the way: the remote once paired, ADB for plain letters,
  /// else the helper's keyboard. A phone types over ADB.
  ///
  /// When the TV needs Omni Den's helper for it (letters plain typing
  /// cannot send), [needsHelper] says so instead of the engine's message.
  Future<bool> typeText(String text, {VoidCallback? needsHelper}) async {
    final (command, args) = isPhone
        ? (TvCalls.text, TvCalls.textArgs(id, text))
        : (RemoteCalls.text, RemoteCalls.textArgs(id, text));
    final result = await client.call(command, args);
    if (result['ok'] == true) return true;
    final helper =
        needsHelper != null &&
        !isPhone &&
        (result['error'] as Map?)?['type'] == 'not_ready';
    if (helper) {
      needsHelper();
    } else {
      showMessage(errorMessage(result));
    }
    return false;
  }

  /// Wakes a TV that is not on and puts one that is on to sleep. Over the
  /// remote the engine picks the key, or wakes it over the network.
  Future<bool> togglePower() async {
    if (!viaRemote) {
      return key(state.isOn ? _sleep : _wakeup);
    }
    final result = await call(
      RemoteCalls.power,
      RemoteCalls.powerArgs(id, on: !state.isOn),
    );
    return result['ok'] == true;
  }

  static const _sleep = 223;
  static const _wakeup = 224;

  /// Opens [package] on the TV.
  Future<bool> launch(String package) async {
    final result = viaRemote
        ? await call(RemoteCalls.launch, RemoteCalls.launchArgs(id, package))
        : await call(TvCalls.app, TvCalls.appArgs(id, package, AppAction.open));
    return result['ok'] == true;
  }

  /// The apps the TV can open, by name: every app over ADB, the ones seen
  /// on screen over the remote. Null when the TV did not say.
  Future<List<LaunchableApp>?> launchable() async {
    if (viaRemote) {
      final result = await client.call(RemoteCalls.apps, TvCalls.idArgs(id));
      if (result['ok'] != true) return null;
      return RemoteCalls.appsOf(result);
    }
    final result = await client.call(TvCalls.apps, TvCalls.launchableArgs(id));
    if (result['ok'] != true) return null;
    return [
      for (final a in TvCalls.appsOf(result))
        if (a.launchable && a.enabled) (package: a.package, label: a.label),
    ];
  }

  Future<bool> setVolume(int level) async {
    if (!setsVolume) return false;
    _generation++;
    final result = await call(TvCalls.volume, TvCalls.volumeArgs(id, level));
    if (result['ok'] == true) {
      // What the TV says it is now, when it says.
      if (result['volume'] case final int reported) level = reported;
      state = TvState(
        power: state.power,
        app: state.app,
        activity: state.activity,
        playing: state.playing,
        volume: level,
        volumeMax: state.volumeMax,
        muted: state.muted,
      );
      _changed();
    }
    return result['ok'] == true;
  }

  /// Runs a transfer, clearing its progress when it ends. With [quiet] the
  /// caller handles the error, so it can ask about a conflict first.
  Future<Json> transfer(
    String command,
    Json args, {
    bool quiet = false,
    String? name,
  }) async {
    progress = (op: command, done: 0, total: null);
    progressName = name;
    _changed();
    try {
      return quiet
          ? await client.call(command, args)
          : await call(command, args);
    } finally {
      progress = null;
      progressName = null;
      _changed();
    }
  }

  void _onEvent(Json event) {
    if (TvCalls.progressOf(event, id) case final p?) {
      progress = p;
      _changed();
      return;
    }
    switch (event['event']) {
      case 'device.stateChanged':
        final device = event['device'];
        if (device is! Map || device['id'] != id) return;
        if (device['state'] is! Map) return;
        final s = TvState.ofDevice(Map<String, Object?>.from(device));
        state = TvState(
          power: s.power ?? state.power,
          app: s.app ?? state.app,
          activity: state.activity,
          playing: s.playing ?? state.playing,
          volume: s.volume ?? state.volume,
          volumeMax: state.volumeMax,
          muted: s.muted ?? state.muted,
        );
        _changed();
      case 'device.offline' || 'device.pollFailed':
        if (event['device'] != id) return;
        if (RemoteCalls.needsPairing({
          'error': {'type': event['errorType']},
        })) {
          // A TV over ADB whose key was taken back asks to pair, the same
          // words as refresh gives, so the banner does not flip each poll.
          needsPairing = true;
          offline = adb ? _letInAgain : null;
          _changed();
          return;
        }
        offline = plainError(
          '${event['errorType'] ?? 'timeout'}',
          event['error'] as String?,
        );
        _changed();
    }
  }
}
