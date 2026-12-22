import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/api/session_calls.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/theme.dart';
import 'package:omniden_app/ui/workbench/workbench_canvas.dart';
import 'package:omniden_app/ui/workbench/workbench_controller.dart';
import 'package:omniden_app/ui/workbench/workbench_page.dart';
import 'package:omniden_engine/omniden_engine.dart';

/// The engine, with every call the app makes kept.
class _Recording implements EngineClient {
  _Recording(this.inner);

  final EngineClient inner;
  final calls = <(String, Map<String, Object?>)>[];

  @override
  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) {
    calls.add((command, args));
    return inner.call(command, args);
  }

  @override
  Stream<Map<String, Object?>> get events => inner.events;
}

/// The workbench on a real engine whose sessions run on the test's own
/// isolate, so fake time drives them. Nothing overrides where the
/// simulator runs: the workbench opens its session in the engine, as the
/// app does, and the CLI and agents see the same session.
void main() {
  late Directory home;
  late OmniEngine engine;
  late _Recording client;

  Future<Map<String, Object?>> outside(
    WidgetTester tester,
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    late Map<String, Object?> r;
    await tester.runAsync(() async => r = await engine.handle(command, args));
    expect(r['ok'], isTrue, reason: '$command: $r');
    return r;
  }

  Future<void> settle(WidgetTester tester, {int rounds = 30}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  WorkbenchController controller(WidgetTester tester) => (tester.state(
    find.byType(WorkbenchCanvas),
  ) as WorkbenchCanvasState).widget.controller;

  Offset body(WidgetTester tester, String part) {
    final canvas =
        tester.state(find.byType(WorkbenchCanvas)) as WorkbenchCanvasState;
    final l = controller(tester).layout!;
    return tester.getTopLeft(find.byType(WorkbenchCanvas)) +
        canvas.toScreen(l.parts.firstWhere((p) => p.id == part).body.center);
  }

  List<String> sessionCalls() => [
    for (final (c, _) in client.calls)
      if (c.startsWith('session.')) c,
  ];

  testWidgets('the workbench runs, pauses, steps and presses through '
      'session commands, in a session the engine lists', (tester) async {
    await tester.runAsync(() async {
      home = await Directory.systemTemp.createTemp('omni_bench_session');
      engine = await OmniEngine.open(
        home: home,
        secrets: InMemorySecretStore(),
        sessionRunner: LocalSessionRunner.new,
      );
      client = _Recording(InProcessEngineClient(engine));
    });
    final made = await outside(tester, 'sim.new', {'lesson': 'uno-06'});
    final id = '${(made['circuit'] as Map)['id']}';
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [engineConnectionProvider.overrideWithValue(client)],
        child: MaterialApp(
          theme: omniTheme(),
          scaffoldMessengerKey: messengerKey,
          home: WorkbenchPage(id: id),
        ),
      ),
    );
    await settle(tester);
    final c = controller(tester);
    expect(sessionCalls().first, SessionCalls.open);

    final listed = await outside(tester, SessionCalls.list);
    final sessions = listed['sessions'] as List;
    expect(sessions, hasLength(1));
    final session = sessions.single as Map;
    expect(session['target'], SessionTarget.chip);
    expect(session['owner'], 'user');

    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await settle(tester);
    expect(c.sim!.running, isTrue);
    expect(c.sim!.timeNs, greaterThan(0));
    expect(c.sim!.parts['led1']!['on'], isFalse);

    final g = await tester.startGesture(body(tester, 'btn'));
    await settle(tester, rounds: 10);
    expect(c.sim!.parts['led1']!['on'], isTrue, reason: 'the press ran');
    await g.up();
    await settle(tester, rounds: 10);
    expect(c.sim!.parts['led1']!['on'], isFalse);

    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await settle(tester, rounds: 5);
    expect(c.sim!.running, isFalse);
    final paused = c.sim!.timeNs;
    await tester.tap(find.byKey(const ValueKey('sim-step')));
    await settle(tester, rounds: 5);
    expect(c.sim!.timeNs, greaterThan(paused));

    // The CLI and agents drive the same session the screen shows.
    await outside(tester, SessionCalls.reset, {'session': session['id']});
    await settle(tester, rounds: 5);
    expect(c.sim!.timeNs, lessThan(paused));

    expect(sessionCalls(), [
      SessionCalls.open,
      SessionCalls.watch,
      SessionCalls.run,
      SessionCalls.input,
      SessionCalls.input,
      SessionCalls.pause,
      SessionCalls.step,
    ]);
    final inputs = [
      for (final (cmd, a) in client.calls)
        if (cmd == SessionCalls.input) a['action'],
    ];
    expect(inputs, ['press', 'release']);

    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 3);
    final after = await outside(tester, SessionCalls.list);
    expect(after['sessions'], isEmpty, reason: 'leaving closes the session');
    await tester.runAsync(() async {
      await engine.close();
      await home.delete(recursive: true);
    });
  });
}
