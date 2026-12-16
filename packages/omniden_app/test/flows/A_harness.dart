// ignore_for_file: file_names
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/app.dart';
import 'package:omniden_engine/omniden_engine.dart';

/// The whole app over the real in-memory engine, for area A's flows.
class FlowApp {
  late Directory home;
  late OmniEngine engine;
  late EngineClient client;

  Future<void> open(WidgetTester tester) => tester.runAsync(() async {
    home = await Directory.systemTemp.createTemp('omni_flow_a');
    engine = await OmniEngine.open(
      home: home,
      secrets: InMemorySecretStore(),
      discoveryTargets: () async => const [],
    );
    client = InProcessEngineClient(engine);
  });

  List<Override> get overrides => [
    engineConnectionProvider.overrideWithValue(client),
    hubErrorProvider.overrideWithValue(null),
  ];

  /// Pumps the app at a phone's width, tall enough that the controls
  /// under test are not behind the tab bar.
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
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(() async {
      await engine.close();
      await home.delete(recursive: true);
    });
    // A connect the engine started in fake time (an ADB pairing a step
    // began) keeps its timeout timer until fake time passes it.
    await tester.pump(const Duration(seconds: 5));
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

/// Scrolls the list on top until [f] is built and in view.
Future<void> reach(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      f,
      300,
      maxScrolls: 300,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
  }
  await tester.ensureVisible(f.first);
  await settle(tester, rounds: 2);
}

/// Reaches and taps [key], then lets the engine answer.
Future<void> tapKey(WidgetTester tester, String key, {int rounds = 12}) async {
  await reach(tester, byKey(key));
  await tester.tap(byKey(key).first);
  await settle(tester, rounds: rounds);
}

/// Taps [label] in the bottom tab bar, or the side rail on a wide screen.
Future<void> openTab(WidgetTester tester, String label) async {
  final bar = byKey('shell-tabs').evaluate().isEmpty
      ? byKey('shell-rail')
      : byKey('shell-tabs');
  await tester.tap(find.descendant(of: bar, matching: find.text(label)));
  await settle(tester);
}

/// The phone's back button, as the system sends it.
Future<void> systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settle(tester, rounds: 40);
}

/// Area A's home on the real engine: lights, a lock and a door sensor on
/// the engine's virtual transport, so every switch and reading goes through
/// the engine's own device path with nothing on a wire.
const lightDriver = {
  'schemaVersion': 1,
  'id': 'flow_light',
  'name': 'Flow light',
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
      'command': {'set': 'brightness', 'value': '{{value}}'},
      'stateJsonPath': r'$.brightness',
      'params': {
        'value': {'type': 'number', 'min': 1, 'max': 100, 'unit': '%'},
      },
    },
  ],
};

const lockDriver = {
  'schemaVersion': 1,
  'id': 'flow_lock',
  'name': 'Flow lock',
  'category': 'security',
  'transport': {'type': 'virtual'},
  'capabilities': [
    {
      'id': 'lock',
      'type': 'toggle',
      'label': 'Locked',
      'command': {'set': 'locked', 'value': '{{value}}'},
      'stateJsonPath': r'$.locked',
    },
  ],
};

/// The engine with the three drivers and [devices] (`id`, `name`,
/// `driver`, `room`), added in order, so the first four are favourites.
Future<FlowApp> openHome(
  WidgetTester tester, {
  List<(String, String, String, String?)> devices = const [
    ('desk', 'Desk lamp', 'flow_light', 'Study'),
    ('hall', 'Hall lamp', 'flow_light', 'Hall'),
    ('front', 'Front door', 'flow_lock', 'Hall'),
  ],
}) async {
  final app = FlowApp();
  await app.open(tester);
  for (final m in [lightDriver, lockDriver]) {
    await app.call(tester, 'driver.register', {'manifest': m});
  }
  for (final (id, name, driver, room) in devices) {
    await app.call(tester, 'device.add', {
      'id': id,
      'name': name,
      'driver': driver,
      'room': ?room,
    });
  }
  return app;
}

/// The device's stored state, read back from the engine.
Future<Map<String, Object?>> stateOf(
  WidgetTester tester,
  FlowApp app,
  String id,
) async {
  final r = await app.call(tester, 'device.get', {'id': id});
  return Map<String, Object?>.from((r['device'] as Map)['state'] as Map);
}

/// Waits until the engine's [id] has [key] at [value].
Future<void> untilState(
  WidgetTester tester,
  FlowApp app,
  String id,
  String key,
  Object? value,
) async {
  for (var i = 0; i < 60; i++) {
    if ((await stateOf(tester, app, id))[key] == value) return;
    await settle(tester, rounds: 2);
  }
  expect((await stateOf(tester, app, id))[key], value);
}

/// Texts under [key], for asserting what a tile or row says.
String textsUnder(String key) => [
  for (final e
      in find
          .descendant(of: byKey(key).first, matching: find.byType(Text))
          .evaluate())
    (e.widget as Text).data ?? (e.widget as Text).textSpan?.toPlainText() ?? '',
].join(' ');

/// Long presses the first widget [key] finds, then lets the sheet open.
Future<void> holdKey(WidgetTester tester, String key) async {
  await reach(tester, byKey(key));
  await tester.longPress(byKey(key).first);
  await settle(tester);
}

/// Taps the text [label] on the page on top.
Future<void> tapText(WidgetTester tester, String label) async {
  await reach(tester, find.text(label));
  await tester.tap(find.text(label).last);
  await settle(tester);
}

Finder textIn(String key, String text) =>
    find.descendant(of: byKey(key), matching: find.textContaining(text));

/// For a test that needs a widget type.
Finder typed<T extends Widget>() => find.byType(T);
