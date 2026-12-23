// ignore_for_file: file_names
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/service/ble.dart';
import 'package:omniden_app/service/sample_images.dart';
import 'package:omniden_app/service/wifi_scan.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/tools/ble/adverts.dart';
import 'package:omniden_app/ui/app.dart';
import 'package:omniden_app/ui/learn/learn_data.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/tools/network/network_providers.dart';
import 'package:omniden_app/ui/tools/tool_providers.dart';
import 'package:omniden_app/ui/workbench/workbench_page.dart';
import 'package:omniden_engine/omniden_engine.dart';

/// A BLE radio that is ready and hears the adverts a test sends.
class FlowRadio implements BleRadio {
  final adverts = StreamController<BleAdvert>.broadcast();

  @override
  Future<BleReady> prepare() async => BleReady.ready;

  @override
  Stream<BleAdvert> scan() => adverts.stream;

  @override
  Future<BleUartLink> connectUart(String id) => throw StateError('none');
}

class _Images implements SampleImages {
  @override
  Future<Uint8List> image(
    String name, {
    void Function(double)? onProgress,
  }) async {
    onProgress?.call(1);
    return Uint8List(8);
  }
}

class _Scanner implements WifiScanner {
  @override
  bool get scansInApp => true;

  @override
  Future<WifiScan> scan() async => (
    state: WifiScanState.ok,
    networks: const <Map<String, Object?>>[
      {'ssid': 'Den', 'channel': 6, 'rssi': -48, 'frequency': 2437},
      {'ssid': 'Next door', 'channel': 6, 'rssi': -71, 'frequency': 2437},
      {'ssid': 'Upstairs', 'channel': 11, 'rssi': -60, 'frequency': 2462},
    ],
  );
}

/// Reads the app's assets straight from the package, as the tests run
/// from it.
class _FileBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(File(key).readAsBytesSync());

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      File(key).readAsStringSync();
}

/// The phone's radios, files and simulators, faked, so every Make page
/// opens in a test.
List<Override> phoneFakes(FlowRadio radio) => [
  learnSimHostProvider.overrideWithValue(LocalSimHost.new),
  workbenchSimHostProvider.overrideWithValue(LocalSimHost.new),
  terminalPrefsStoreProvider.overrideWithValue(MemoryTerminalPrefsStore()),
  bleRadioProvider.overrideWithValue(radio),
  sampleImagesProvider.overrideWithValue(_Images()),
  sampleBundleProvider.overrideWithValue(_FileBundle()),
  sampleTempDirProvider.overrideWithValue(() async => Directory.systemTemp),
  flashRouteProvider.overrideWithValue(FlashRoute.phone),
  netSystemProvider.overrideWithValue(NetSystem.android),
  wifiScannerProvider.overrideWithValue(_Scanner()),
  wifiNamePermissionProvider.overrideWithValue(() async => true),
];

/// The whole app, the shell and every tab, on a real engine in a home of
/// its own, with the phone's radios and files faked. The engine runs
/// outside fake time, so [settle] lets it answer.
class FlowApp {
  late Directory home;
  late OmniEngine engine;
  late EngineClient client;
  final radio = FlowRadio();

  Future<void> open(WidgetTester tester) => tester.runAsync(() async {
    home = await Directory.systemTemp.createTemp('omni_flow');
    engine = await OmniEngine.open(home: home, secrets: InMemorySecretStore());
    client = InProcessEngineClient(engine);
  });

  List<Override> get overrides => [
    engineConnectionProvider.overrideWithValue(client),
    hubErrorProvider.overrideWithValue(null),
    ...phoneFakes(radio),
  ];

  /// Pumps the app at a phone's size, tall enough that the controls under
  /// test are not behind the tab bar.
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(412, 1800),
    List<Override> extra = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [...overrides, ...extra],
        child: const OmniDenApp(),
      ),
    );
    await settle(tester);
  }

  /// Takes the app down and closes the engine, so no timer outlives the
  /// test.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 3);
    // Discovery the app started waits on timers in fake time.
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(() async {
      await engine.close();
      await home.delete(recursive: true);
    });
  }

  /// Calls the engine directly, as the CLI would, to set up or read back.
  Future<Map<String, Object?>> call(
    WidgetTester tester,
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    late Map<String, Object?> r;
    await tester.runAsync(() async => r = await engine.handle(command, args));
    expect(r['ok'], isTrue, reason: '$command: $r');
    return r;
  }
}

/// Lets the engine answer and the screen catch up, in short steps of real
/// and fake time.
Future<void> settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// Waits, a step at a time, until [f] finds something.
Future<void> until(WidgetTester tester, Finder f, {int rounds = 80}) async {
  for (var i = 0; i < rounds && f.evaluate().isEmpty; i++) {
    await settle(tester, rounds: 1);
  }
  expect(f, findsWidgets, reason: 'waited for $f');
}

Finder byKey(String key) => find.byKey(ValueKey(key));

/// Scrolls the nearest list down until [f] is built and in view.
Future<void> reach(WidgetTester tester, Finder f, {Finder? scrollable}) async {
  if (f.evaluate().isEmpty) {
    // The list of the page on top: the one a finger in its middle hits. A
    // page still sliding in or loading has none yet, so wait for one.
    final list = scrollable ?? find.byType(Scrollable).hitTestable();
    for (
      var i = 0;
      i < 200 && f.evaluate().isEmpty && list.evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    if (f.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        f,
        300,
        maxScrolls: 300,
        scrollable: list.first,
      );
    }
  }
  await tester.ensureVisible(f.first);
  await settle(tester, rounds: 2);
}

/// Reaches and taps [key], then lets the engine answer.
Future<void> tapKey(
  WidgetTester tester,
  String key, {
  Finder? scrollable,
  int rounds = 12,
}) async {
  await reach(tester, byKey(key), scrollable: scrollable);
  await tester.tap(byKey(key).first);
  await settle(tester, rounds: rounds);
}

/// Taps [label] in the bottom tab bar, or in the side rail on a wide
/// screen.
Future<void> openTab(WidgetTester tester, String label) async {
  final bar = byKey('shell-tabs').evaluate().isEmpty
      ? byKey('shell-rail')
      : byKey('shell-tabs');
  await tester.tap(find.descendant(of: bar, matching: find.text(label)));
  await settle(tester);
}

/// The phone's back button, through the shell as the system sends it.
Future<void> systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  // The page slides away before the one under it takes taps.
  await settle(tester, rounds: 40);
}
