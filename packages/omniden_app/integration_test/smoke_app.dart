import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/service/permissions.dart';
import 'package:omniden_app/service/phone_files.dart';
import 'package:omniden_app/startup.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/home/home_data.dart';
import 'package:omniden_app/ui/settings/whats_new.dart';
import 'package:omniden_engine/omniden_engine.dart';
// ignore: implementation_imports, the WiZ manifest copied onto another port
import 'package:omniden_engine/src/manifest/built_in_drivers.g.dart';
import 'package:path_provider/path_provider.dart';

import 'fake_bulb.dart';

/// Where the suite's bulb is: `--dart-define=OMNI_SMOKE_BULB=host:port`,
/// such as `10.0.2.2:38899` for a bulb on the computer running the
/// emulator. Without it the suite starts one in its own process on
/// loopback.
const bulbAt = String.fromEnvironment('OMNI_SMOKE_BULB');

/// The engine's client, counting the calls still waiting for a reply, so
/// the suite waits for the engine rather than for a fixed time.
class CountingClient implements EngineClient {
  CountingClient(this.inner);

  final InProcessEngineClient inner;
  var pending = 0;

  @override
  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    pending++;
    try {
      return await inner.call(command, args);
    } finally {
      pending--;
    }
  }

  @override
  Stream<Map<String, Object?>> get events => inner.events;
}

/// A first run's store kept in memory, where the phone's preferences are
/// not there (the headless run).
class MemoryFirstRun implements FirstRunStore {
  MemoryFirstRun({this.finished = false});

  bool finished;

  @override
  Future<bool> done() async => finished;

  @override
  Future<void> markDone() async => finished = true;
}

/// The Download folder of the headless run: a temporary folder, so it
/// never writes into the computer's own Downloads.
class TempPhoneFiles extends NoPhoneFiles {
  const TempPhoneFiles(this.dir);

  final Directory dir;

  @override
  Future<String?> downloadsDir() async => dir.path;
}

/// The app on a real engine and a fake bulb, launched the way the phone
/// launches it, with the steps the suite drives it through.
class SmokeApp {
  SmokeApp._(this.tester);

  final WidgetTester tester;
  late final Directory home;
  late final CountingClient client;
  late final String bulbHost;
  late final int bulbPort;
  late final BulbProbe bulb;
  FakeBulb? _ownBulb;
  Started? _started;

  /// The driver the Add form picks: the built-in WiZ driver when the bulb
  /// is on the WiZ port, else that driver copied onto the bulb's port.
  late final String driver;

  bool get onPhone => Platform.isAndroid;

  /// Opens the engine with its hub running, as the phone does, and resets
  /// the bulb. [firstRun] makes this launch the phone's first: on Android
  /// 17 its engine opens before Omni Den may use the local network, as on
  /// a new install, and the test asks for it with [grantLocalNetwork].
  static Future<SmokeApp> open(
    WidgetTester tester, {
    bool firstRun = false,
  }) async {
    final app = SmokeApp._(tester);
    await tester.runAsync(() => app._open(grantLater: firstRun));
    if (firstRun) await tester.runAsync(app._forgetFirstRun);
    return app;
  }

  /// Whether this phone has yet to let Omni Den use the local network.
  bool localNetworkMissing = false;

  Future<void> _open({required bool grantLater}) async {
    home = await Directory.systemTemp.createTemp('omni_smoke');
    if (bulbAt.isEmpty) {
      final own = _ownBulb = await FakeBulb.start();
      bulbHost = InternetAddress.loopbackIPv4.address;
      bulbPort = own.port;
    } else {
      final at = bulbAt.split(':');
      bulbHost = at.first;
      bulbPort = at.length > 1 ? int.parse(at[1]) : wizPort;
    }
    bulb = BulbProbe(bulbHost, bulbPort);
    final remote = onPhone && bulbHost != InternetAddress.loopbackIPv4.address;
    localNetworkMissing = remote && !await _hasLocalNetwork();
    if (localNetworkMissing && !grantLater) await _untilLocalNetwork();
    if (!localNetworkMissing || !grantLater) await bulb.reset();
    final started = _started = await startEngine(
      home: home,
      secrets: InMemorySecretStore(),
      wizListenPort: await freeUdpPort(),
      boardHelloPort: await freeUdpPort(),
    );
    client = CountingClient(started.client as InProcessEngineClient);
    expect(started.hubError, isNull);
    if (bulbPort == wizPort) {
      driver = 'philips_wiz_udp';
    } else {
      driver = 'smoke_wiz';
      final manifest = jsonDecode(
        builtInDriverSources['philips_wiz_udp.omni_driver.json']!,
      ) as Map<String, Object?>;
      await ok('driver.register', {
        'manifest': {
          ...manifest,
          'id': driver,
          'name': 'Smoke WiZ light',
          'transport': {
            ...manifest['transport'] as Map<String, Object?>,
            'port': bulbPort,
          },
        },
      });
    }
  }

  static const _permissions = MethodChannel(Permissions.channelName);

  Future<bool> _hasLocalNetwork() async =>
      (await _permissions.invokeMapMethod<String, Object?>(
        'status',
      ))?['localNetwork'] ==
      true;

  /// Android 17 and later let an app reach the local network, 10.0.2.2
  /// included, only once it has the local network permission, and a test
  /// cannot tap the system's dialog. This asks tool/grant_local_network.sh,
  /// running beside the suite, to grant it: the file it looks for in the
  /// app's cache. Then it waits for the grant.
  Future<void> _untilLocalNetwork() async {
    final cache = await getTemporaryDirectory();
    await File('${cache.path}/omni-grant-local-network').writeAsString('1');
    for (var i = 0; i < 240; i++) {
      if (await _hasLocalNetwork()) return;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    fail(
      'Omni Den has no local network permission, so it cannot reach the bulb '
      'at $bulbHost. Run tool/grant_local_network.sh <serial> & beside the '
      'suite.',
    );
  }

  /// The person allows local network access part way through, as the
  /// system's dialog would: granted from outside, then the bulb is reset
  /// now that it can be reached. A no-op where nothing was missing.
  Future<void> grantLocalNetwork() async {
    if (!localNetworkMissing) return;
    await real(() async {
      await _untilLocalNetwork();
      await bulb.reset();
    });
    localNetworkMissing = false;
  }

  /// A phone that has never opened Omni Den: no first run done and no
  /// version seen.
  Future<void> _forgetFirstRun() async {
    if (!onPhone) return;
    await FlutterForegroundTask.removeData(key: 'first_run_done');
    final seen = File(
      '${(await getApplicationSupportDirectory()).path}/seen_version',
    );
    if (await seen.exists()) await seen.delete();
  }

  /// Adds the bulb by the engine, as the CLI would, for a test that starts
  /// past the Add form.
  Future<void> addBulb(String id, String name, {String room = 'Lounge'}) => ok(
    'device.add',
    {'id': id, 'name': name, 'driver': driver, 'host': bulbHost, 'room': room},
  );

  /// Sends [command] straight to the engine and expects it to succeed.
  Future<Map<String, Object?>> ok(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await client.inner.call(command, args);
    expect(r['ok'], isTrue, reason: '$command: $r');
    return r;
  }

  /// Runs [f] in real time, for the engine and the bulb.
  Future<T> real<T>(Future<T> Function() f) async =>
      (await tester.runAsync(f)) as T;

  /// The bulb's pilot, read from the bulb itself.
  Future<Map<String, Object?>> pilot() => real(bulb.pilot);

  /// Waits until the bulb's pilot has [key] at [value].
  Future<void> untilBulb(String key, Object? value) async {
    Map<String, Object?> last = const {};
    for (var i = 0; i < 60; i++) {
      last = await pilot();
      if (last[key] == value) return;
      await settle(rounds: 4);
    }
    fail('the bulb never had $key at $value, it has $last');
  }

  /// Shows the app as the phone's launcher does, at a phone's size.
  /// The first run's launch keeps the phone's own first-run and seen
  /// version records, so it runs as a new install does.
  /// [firstRunDone] launches an empty home past its first run, as a phone
  /// that has been set up and has nothing added yet.
  Future<void> launch({
    bool firstRun = false,
    bool firstRunDone = false,
    List<Override> extra = const [],
  }) async {
    if (firstRunDone && onPhone) {
      await real(
        () =>
            FlutterForegroundTask.saveData(key: 'first_run_done', value: true),
      );
    }
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final downloads = onPhone
        ? null
        : await real(() => home.createTemp('downloads'));
    await tester.pumpWidget(
      Launcher(
        start: () async => (client: client, hubError: null),
        platform: [
          phoneFilesProvider.overrideWithValue(
            onPhone ? const PluginPhoneFiles() : TempPhoneFiles(downloads!),
          ),
          if (!onPhone)
            firstRunStoreProvider.overrideWithValue(
              MemoryFirstRun(finished: !firstRun),
            ),
          // What's New is not under test, and a home set up past the first
          // run would show it on a phone that has seen no version yet.
          if (!firstRun || !onPhone)
            seenVersionProvider.overrideWithValue(const _Seen()),
          ...extra,
        ],
      ),
    );
    await settle();
  }

  /// Lets the engine answer and the screen catch up: done once no call is
  /// waiting and no frame is due, or the screen has had a while with no
  /// call waiting (a spinner keeps asking for frames).
  Future<void> settle({int rounds = 300}) async {
    var quiet = 0;
    var idle = 0;
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 30));
      final waiting = client.pending > 0;
      quiet = waiting || tester.binding.hasScheduledFrame ? 0 : quiet + 1;
      idle = waiting ? 0 : idle + 1;
      if (quiet >= 3 || idle >= 15) return;
    }
  }

  /// Waits until [finder] finds something.
  Future<void> waitFor(Finder finder, {int seconds = 20}) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (finder.evaluate().isEmpty && DateTime.now().isBefore(end)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      finder,
      findsWidgets,
      reason: 'waited for $finder, and the screen shows ${shown()}',
    );
  }

  /// Waits until [done] holds, failing with [what] and the screen.
  Future<void> waitUntil(
    bool Function() done, {
    required String what,
    int seconds = 20,
  }) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (!done() && DateTime.now().isBefore(end)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done(), isTrue, reason: '$what, and the screen shows ${shown()}');
  }

  /// The texts and keys on screen, for a failure to say where it stopped.
  String shown() {
    final texts = <String>{
      for (final e in find.byType(Text).evaluate())
        if ((e.widget as Text).data case final String t) t,
    };
    final keys = <String>{
      for (final e
          in find
              .byWidgetPredicate((w) => w.key is ValueKey<String>)
              .hitTestable()
              .evaluate())
        (e.widget.key! as ValueKey<String>).value,
    };
    return 'texts ${texts.take(40).join(' | ')}; keys ${keys.take(60).join(', ')}';
  }

  /// Brings the first match of [finder] into view, scrolling the list on
  /// top when it is not built yet.
  Future<void> reach(Finder finder, {Finder? scrollable}) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        300,
        maxScrolls: 100,
        scrollable: scrollable ?? find.byType(Scrollable).hitTestable().first,
      );
    }
    await tester.ensureVisible(finder.first);
    await tester.pump();
  }

  /// Waits for, reaches and taps the first match of [finder].
  Future<void> tap(Finder finder, {Finder? scrollable}) async {
    await waitFor(finder);
    await reach(finder, scrollable: scrollable);
    await tester.tap(finder.first);
    await settle();
  }

  Future<void> tapKey(String key, {Finder? scrollable}) =>
      tap(find.byKey(ValueKey(key)), scrollable: scrollable);

  Future<void> tapText(String text) => tap(find.text(text));

  /// Types [text] into the field under [key].
  Future<void> type(String key, String text) async {
    final field = find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(EditableText),
    );
    await waitFor(field);
    await reach(field);
    await tester.enterText(field.first, text);
    await settle();
  }

  Future<void> openTab(String name) => tapKey('tab-$name');

  /// The phone's back button.
  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await settle();
  }

  /// Takes the app down and closes the engine and the bulb.
  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    await settle(rounds: 20);
    await tester.runAsync(() async {
      await _started?.client.call('hub.stop');
      await client.inner.engine.close();
      _ownBulb?.close();
      await home.delete(recursive: true);
    });
  }
}

/// A seen version that always says this one, so no What's New shows.
class _Seen implements SeenVersion {
  const _Seen();

  @override
  Future<String?> read() async => appVersion;

  @override
  Future<void> write(String version) async {}
}

/// A UDP port nothing is bound to right now.
Future<int> freeUdpPort() async {
  final socket = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  socket.close();
  return port;
}
