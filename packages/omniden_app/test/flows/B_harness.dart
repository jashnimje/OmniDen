// ignore_for_file: file_names
// The app shell on the real engine, for the area B flow tests: the engine
// opens in a temp folder, every engine call runs on the real clock, and
// [RealHome.settle] lets both the engine and the widgets finish.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/app.dart';
import 'package:omniden_engine/omniden_engine.dart';

/// A light on the virtual transport: commands are taken as sent.
const testLight = {
  'schemaVersion': 1,
  'id': 'test_light',
  'name': 'Test light',
  'category': 'lighting',
  'transport': {'type': 'virtual'},
  'capabilities': [
    {
      'id': 'power',
      'type': 'toggle',
      'label': 'Power',
      'command': {'set': 'power', 'value': '{{value}}'},
      'stateJsonPath': r'$.power',
    },
    {
      'id': 'brightness',
      'type': 'level',
      'label': 'Brightness',
      'params': {
        'value': {'type': 'number', 'min': 0, 'max': 100, 'unit': '%'},
      },
      'command': {'set': 'brightness', 'value': '{{value}}'},
      'stateJsonPath': r'$.brightness',
    },
  ],
};

/// A door sensor whose reading a test sets through its toggle.
const testDoor = {
  'schemaVersion': 1,
  'id': 'test_door',
  'name': 'Test door',
  'category': 'sensor',
  'transport': {'type': 'virtual'},
  'capabilities': [
    {
      'id': 'contact',
      'type': 'sensor',
      'label': 'Open',
      'stateJsonPath': r'$.contact',
    },
    {
      'id': 'set_reading',
      'type': 'toggle',
      'label': 'Set reading',
      'command': {'set': 'contact', 'value': '{{value}}'},
      'stateJsonPath': r'$.contact',
    },
  ],
};

/// Counts the engine calls still waiting, so [RealHome.settle] knows when
/// the app has nothing left to hear back.
class CountingClient implements EngineClient {
  CountingClient(this.inner);

  final EngineClient inner;
  var pending = 0;
  final calls = <String>[];

  @override
  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    pending++;
    calls.add(command);
    try {
      // On the real clock, so the engine's own timers are real ones and not
      // the test's fake ones.
      return await Zone.root.run(() => inner.call(command, args));
    } finally {
      pending--;
    }
  }

  @override
  Stream<Map<String, Object?>> get events => inner.events;
}

/// A UDP port that was free a moment ago.
Future<int> freeUdpPort() async {
  final s = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = s.port;
  s.close();
  return port;
}

/// Starts [engine]'s hub without clashing with tests running beside it.
/// The WiZ socket takes a port the system picks (0). Board hellos need a
/// port named up front, and one seen free can be taken by another test
/// before the hub binds it, so a busy one is swapped for another.
Future<void> startHubOnFreePorts(
  OmniEngine engine, {
  Future<int> Function() freePort = freeUdpPort,
  int tries = 5,
}) async {
  for (var left = tries; ; left--) {
    final hub = await engine.handle('hub.start', {
      'wizPort': 0,
      'helloPort': await freePort(),
    });
    if (hub['ok'] == true) return;
    final error = hub['error'];
    final busy =
        error is Map && '${error['message']}'.startsWith('cannot listen');
    if (!busy || left <= 1) fail('hub.start: $hub');
  }
}

/// A home on the real engine, and the app shown over it.
class RealHome {
  RealHome._(this.tester, this.dir, this.engine)
    : client = CountingClient(InProcessEngineClient(engine));

  final WidgetTester tester;
  final Directory dir;
  final OmniEngine engine;
  final CountingClient client;

  /// Opens a fresh engine with a lamp, a hall light and a door, and a
  /// person, unless [devices] is false.
  static Future<RealHome> open(
    WidgetTester tester, {
    bool devices = true,
  }) async {
    final home = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('omni_flow_b');
      final engine = await OmniEngine.open(
        home: dir,
        secrets: InMemorySecretStore(),
        discoveryTargets: () async => const [],
        latestRelease: () async => null,
      );
      // The hub's runtime runs automations, as on the phone.
      await startHubOnFreePorts(engine);
      return RealHome._(tester, dir, engine);
    });
    addTearDown(home!.close);
    if (devices) {
      for (final (command, args) in <(String, Map<String, Object?>)>[
        ('driver.register', {'manifest': testLight}),
        ('driver.register', {'manifest': testDoor}),
        (
          'device.add',
          {
            'id': 'lamp',
            'name': 'Desk lamp',
            'driver': 'test_light',
            'room': 'Study',
          },
        ),
        (
          'device.add',
          {
            'id': 'hall',
            'name': 'Hall light',
            'driver': 'test_light',
            'room': 'Hall',
          },
        ),
        (
          'device.add',
          {'id': 'door', 'name': 'Back door', 'driver': 'test_door'},
        ),
        ('device.add', {'id': 'jade', 'name': 'Jade', 'driver': 'person'}),
      ]) {
        await home.ok(command, args);
      }
    }
    return home;
  }

  Future<void> close() async {
    await tester.runAsync(() async {
      await engine.close();
      await dir.delete(recursive: true);
    });
  }

  /// [command] on the engine, as the CLI would send it.
  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async => (await tester.runAsync(() => engine.handle(command, args)))!;

  /// [call], expecting it to work.
  Future<Map<String, Object?>> ok(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await call(command, args);
    expect(r['ok'], isTrue, reason: '$command: $r');
    return r;
  }

  /// A device's state as the engine has it.
  Future<Map<String, Object?>> state(String id) async => Map.from(
    ((await ok('device.get', {'id': id}))['device'] as Map)['state'] as Map,
  );

  /// Shows the app on this engine at phone size, [size] in physical
  /// pixels at a 3x ratio.
  Future<void> pumpApp({
    Size size = const Size(1236, 2800),
    List<Override> overrides = const [],
    Brightness brightness = Brightness.dark,
  }) async {
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineConnectionProvider.overrideWithValue(client),
          hubErrorProvider.overrideWithValue(null),
          ...overrides,
        ],
        child: const OmniDenApp(),
      ),
    );
    await settle();
  }

  /// Lets engine calls answer on the real clock and the widgets build and
  /// animate, until nothing is waiting for a few rounds in a row.
  Future<void> settle({int rounds = 400}) async {
    var quiet = 0;
    var idle = 0;
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      final waiting = client.pending > 0;
      quiet = waiting || tester.binding.hasScheduledFrame ? 0 : quiet + 1;
      // A spinner or a pulse keeps asking for frames: with no call
      // waiting for a second of screen time, that is as settled as it gets.
      idle = waiting ? 0 : idle + 1;
      if (quiet >= 4 || idle >= 20) {
        if (Platform.environment['FLOW_SETTLE'] != null) {
          // ignore: avoid_print
          print('settled after $i rounds${quiet >= 4 ? '' : ' (frames)'}');
        }
        return;
      }
    }
  }

  /// Waits, on both clocks, until [finder] finds something: a message
  /// can wait behind the one before it. Fails when it never does.
  Future<void> waitFor(
    Finder finder, {
    Duration within = const Duration(seconds: 12),
  }) async {
    for (
      var t = Duration.zero;
      t < within;
      t += const Duration(milliseconds: 100)
    ) {
      if (finder.evaluate().isNotEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finder, findsWidgets);
  }

  /// Taps Undo in the message on screen, once it has slid fully in.
  Future<void> tapUndo() async {
    final undo = find.widgetWithText(SnackBarAction, 'Undo');
    await waitFor(undo);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(undo.last);
    await settle();
  }

  /// Taps [finder], the first match, and settles.
  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder.first);
    await tester.pump();
    await tester.tap(finder.first);
    await settle();
  }

  /// Taps the widget with [key].
  Future<void> tapKey(String key) => tap(find.byKey(ValueKey(key)));

  /// Taps the text [text].
  Future<void> tapText(String text) => tap(find.text(text));

  /// Opens the tab [label].
  Future<void> openTab(String label) => tap(
    find.descendant(
      of: find.byKey(const ValueKey('shell-tabs')),
      matching: find.text(label),
    ),
  );

  /// Prints every text on screen, to see where a flow went.
  void dump([String label = '']) {
    final texts = [
      for (final e in find.byType(Text).evaluate())
        if ((e.widget as Text).data case final String t) t,
      for (final e in find.byType(RichText).evaluate())
        (e.widget as RichText).text.toPlainText(),
    ];
    // ignore: avoid_print
    print('--- $label\n${texts.toSet().join(' | ')}');
  }

  /// Goes back one page, as the system back does.
  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await settle();
  }
}
