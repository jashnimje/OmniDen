import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/local_sessions.dart';
import 'package:omniden_app/api/session_calls.dart';
import 'package:omniden_app/ui/simulator/sim_controller.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/simulator/simulator_block.dart';
import 'package:omniden_app/ui/theme.dart';

String _asset(String path) => File('assets/samples/$path').readAsStringSync();

SimSource _sample(String id) =>
    SimSource(circuit: _asset('$id/circuit.yaml'), hex: _asset('$id/uno.hex'));

String _lesson(String dir, String file) =>
    File('../../lessons/$dir/$file').readAsStringSync();

/// The engine's session commands on this isolate, with every call kept.
class _Sessions {
  final client = LocalSessions();

  SimHost host(SimSource source) =>
      SessionSimHost(client, source, onClose: client.close);

  List<String> get names => [for (final (c, _) in client.calls) c];

  /// The calls since [from], each `[command, args]` without the session.
  List<List<Object?>> since(int from) => [
    for (final (c, a) in client.calls.skip(from))
      [
        c,
        {...a}..remove('session'),
      ],
  ];
}

Future<void> _pump(WidgetTester tester, SimController c) async {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: omniTheme(brightness: Brightness.dark),
      home: Scaffold(
        body: SingleChildScrollView(child: SimulatorBlock(controller: c)),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _run(WidgetTester tester, Duration d) async {
  final frames = d.inMicroseconds ~/ 16667 + 1;
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(microseconds: 16667));
  }
}

Future<void> _done(WidgetTester tester, SimController c) async {
  await tester.pumpWidget(const SizedBox());
  c.dispose();
  await tester.pump();
}

void main() {
  testWidgets('every control of the block is a session command', (
    tester,
  ) async {
    final s = _Sessions();
    final c = SimController(_sample('button_debounce'), host: s.host);
    await _pump(tester, c);
    await _run(tester, const Duration(milliseconds: 50));
    expect(s.names.first, SessionCalls.open);
    final open = s.client.calls.first.$2;
    expect(open['frames'], SessionCalls.screenFrames);
    expect(open['parts'], isFalse);

    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await _run(tester, const Duration(milliseconds: 200));
    expect(c.running, isTrue);
    expect(c.timeNs, greaterThan(0), reason: 'frames came from the session');
    expect(c.serialText, contains('Press the button'));

    var at = s.client.calls.length;
    final hold = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('sim-press-btn'))),
    );
    await _run(tester, const Duration(milliseconds: 120));
    await hold.up();
    await _run(tester, const Duration(milliseconds: 120));
    expect(s.since(at), [
      [
        SessionCalls.input,
        {'part': 'btn', 'action': 'press'},
      ],
      [
        SessionCalls.input,
        {'part': 'btn', 'action': 'release'},
      ],
    ]);
    expect(c.serialText, contains('presses: 1'));

    at = s.client.calls.length;
    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await _run(tester, const Duration(milliseconds: 50));
    expect(c.running, isFalse);
    final paused = c.timeNs;
    await tester.tap(find.byKey(const ValueKey('sim-step')));
    await _run(tester, const Duration(milliseconds: 50));
    expect(c.timeNs, greaterThan(paused));
    await tester.tap(find.byKey(const ValueKey('sim-reset')));
    await _run(tester, const Duration(milliseconds: 50));
    expect(c.timeNs, lessThan(paused));
    await tester.tap(find.byKey(const ValueKey('sim-speed')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sim-speed-2.0')).last);
    await _run(tester, const Duration(milliseconds: 50));
    expect(s.since(at).map((c) => c[0]), [
      SessionCalls.pause,
      SessionCalls.step,
      SessionCalls.reset,
      SessionCalls.speed,
    ]);
    expect(s.since(at)[1][1], SessionCalls.stepArgs());
    expect(s.since(at)[3][1], {'value': 2.0});
    expect(
      s.names.where((n) => !n.startsWith('session.')),
      isEmpty,
      reason: 'the block sends nothing but session commands',
    );
    await _done(tester, c);
    expect(s.names.last, SessionCalls.close);
  });

  testWidgets('the controller sends each control as its session command', (
    tester,
  ) async {
    final s = _Sessions();
    final c = SimController(
      SimSource(
        circuit: _lesson('esp32/07-web-page', 'circuit.yaml'),
        sketch: _lesson('esp32/07-web-page', 'sketch/sketch.ino'),
      ),
      host: s.host,
    );
    await tester.pump();
    final viewer = Object();
    final at = s.client.calls.length;
    c
      ..setVisible(viewer, true)
      ..run()
      ..watchPins([2])
      ..writeSerial('hello\n')
      ..control('pot', 'position', 0.5)
      ..setProp('r1', 'ohms', 1000)
      ..fetch('/')
      ..publish('omni/test', 'on')
      ..bleConnect(true)
      ..bleWrite('svc/chr', 'x')
      ..bleConnect(false)
      ..pause();
    await _run(tester, const Duration(milliseconds: 50));
    expect(s.since(at), [
      [SessionCalls.run, <String, Object?>{}],
      [
        SessionCalls.watch,
        {
          'pins': [2],
        },
      ],
      [
        SessionCalls.serialWrite,
        {'text': 'hello\n'},
      ],
      [
        SessionCalls.input,
        {'part': 'pot', 'action': 'set', 'name': 'position', 'value': 0.5},
      ],
      [
        SessionCalls.prop,
        {'part': 'r1', 'name': 'ohms', 'value': 1000},
      ],
      [
        SessionCalls.net,
        {'action': 'fetch', 'url': '/'},
      ],
      [
        SessionCalls.net,
        {'action': 'publish', 'topic': 'omni/test', 'payload': 'on'},
      ],
      [
        SessionCalls.net,
        {'action': 'connect'},
      ],
      [
        SessionCalls.net,
        {'action': 'write', 'characteristic': 'svc/chr', 'value': 'x'},
      ],
      [
        SessionCalls.net,
        {'action': 'disconnect'},
      ],
      [SessionCalls.pause, <String, Object?>{}],
    ]);
    expect(c.hasNetwork, isTrue);
    c.setVisible(viewer, false);
    c.dispose();
    await tester.pump();
  });

  testWidgets('a program the target cannot run shows why from the engine', (
    tester,
  ) async {
    final s = _Sessions();
    final esp = _lesson('esp32/01-board-and-pins', 'circuit.yaml');
    final c = SimController(
      SimSource(circuit: esp, hex: _asset('blink/uno.hex')),
      host: s.host,
    );
    await tester.pump();
    await tester.pump();
    expect(c.error, contains('no chip model'));
    c.dispose();
    await tester.pump();
  });
}
