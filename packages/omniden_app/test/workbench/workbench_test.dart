import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/simulator/breadboard_layout.dart';
import 'package:omniden_app/ui/simulator/sim_controller.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/theme.dart';
import 'package:omniden_app/ui/workbench/workbench_canvas.dart';
import 'package:omniden_app/ui/workbench/workbench_controller.dart';
import 'package:omniden_app/ui/workbench/part_library.dart';
import 'package:omniden_app/ui/workbench/workbench_list_page.dart';
import 'package:omniden_app/ui/workbench/workbench_page.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_sim/omniden_sim.dart';

/// A real engine in a home of its own, opened and closed outside fake
/// time.
class _Bench {
  late Directory home;
  late OmniEngine engine;
  late EngineClient client;

  Future<void> open(WidgetTester tester, {Directory? at}) async {
    await tester.runAsync(() async {
      home = at ?? await Directory.systemTemp.createTemp('omni_bench');
      engine = await OmniEngine.open(
        home: home,
        secrets: InMemorySecretStore(),
      );
      client = InProcessEngineClient(engine);
    });
  }

  Future<Map<String, Object?>> call(
    WidgetTester tester,
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    late Map<String, Object?> r;
    await tester.runAsync(() async => r = await client.call(command, args));
    expect(r['ok'], isTrue, reason: '$command: $r');
    return r;
  }

  Future<void> close(WidgetTester tester, {bool delete = true}) =>
      tester.runAsync(() async {
        await engine.close();
        if (delete) await home.delete(recursive: true);
      });
}

Future<String> _newCircuit(_Bench b, WidgetTester tester) async {
  final r = await b.call(tester, 'sim.new', {'name': 'Test', 'board': 'uno'});
  return '${(r['circuit'] as Map)['id']}';
}

Future<void> _pump(
  WidgetTester tester,
  _Bench b,
  String id, {
  Size size = const Size(1280, 900),
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        engineConnectionProvider.overrideWithValue(b.client),
        workbenchSimHostProvider.overrideWithValue(LocalSimHost.new),
      ],
      child: MaterialApp(
        theme: omniTheme(brightness: brightness),
        scaffoldMessengerKey: messengerKey,
        home: WorkbenchPage(id: id),
      ),
    ),
  );
  await _settle(tester);
}

/// Lets the engine answer and the screen catch up.
Future<void> _settle(WidgetTester tester, {int rounds = 30}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> _done(WidgetTester tester, _Bench b) async {
  await tester.pumpWidget(const SizedBox());
  await _settle(tester, rounds: 2);
  await b.close(tester);
}

WorkbenchController _controller(WidgetTester tester) => (tester.state(
  find.byType(WorkbenchCanvas),
) as WorkbenchCanvasState).widget.controller;

WorkbenchCanvasState _canvas(WidgetTester tester) =>
    tester.state(find.byType(WorkbenchCanvas)) as WorkbenchCanvasState;

/// Where drawing point [at] is on the screen.
Offset _screen(WidgetTester tester, Offset at) =>
    tester.getTopLeft(find.byType(WorkbenchCanvas)) +
    _canvas(tester).toScreen(at);

Offset _pin(WidgetTester tester, String part, String pin) {
  final l = _controller(tester).layout!;
  return _screen(tester, l.parts.firstWhere((p) => p.id == part).pins[pin]!);
}

Offset _body(WidgetTester tester, String part) {
  final l = _controller(tester).layout!;
  return _screen(tester, l.parts.firstWhere((p) => p.id == part).body.center);
}

Future<void> _tapAt(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await _settle(tester);
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(ValueKey(key)));
  await _settle(tester);
}

Future<void> _placeFromLibrary(WidgetTester tester, String kind) async {
  if (find.byKey(const ValueKey('workbench-library')).evaluate().isEmpty) {
    await _tapKey(tester, 'workbench-add');
  }
  final c = _controller(tester);
  final before = c.doc?.parts.length ?? 0;
  await _tapKey(tester, 'workbench-part-$kind');
  // A busy machine answers later: wait for the engine, not a fixed time.
  for (var i = 0; i < 20 && (c.doc?.parts.length ?? 0) == before; i++) {
    await _settle(tester, rounds: 10);
  }
}

void main() {
  testWidgets('a part from the library lands on the breadboard seated and '
      'selected, and a drag past the dead zone moves it', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _newCircuit(b, tester);
    await _pump(tester, b, id);
    await _placeFromLibrary(tester, 'led');
    final c = _controller(tester);
    expect(c.doc!.part('led1'), isNotNull);
    expect(c.selected, {'led1'});
    expect(c.pins['led1.anode'], PinState.seated);
    expect(c.pins['led1.cathode'], PinState.seated);
    final before = c.doc!.part('led1')!.at;

    // A small wobble is still a tap, not a move.
    final g = await tester.startGesture(_body(tester, 'led1'));
    await g.moveBy(const Offset(4, 3));
    await g.up();
    await _settle(tester);
    expect(c.doc!.part('led1')!.at, before);

    // A real drag moves it by whole holes.
    final scale = _canvas(tester).scale;
    final drag = await tester.startGesture(_body(tester, 'led1'));
    for (var i = 1; i <= 6; i++) {
      await drag.moveBy(Offset(0, pitch * scale * 4 / 6));
      await tester.pump();
    }
    await drag.up();
    await _settle(tester);
    expect(c.doc!.part('led1')!.at, before + const GridPoint(0, 4));
    expect(c.pins['led1.anode'], PinState.seated);

    // With the LED still selected the library stays in reach.
    await _tapKey(tester, 'workbench-library-close');
    expect(c.selected, {'led1'});
    await _tapKey(tester, 'workbench-bar-add');
    expect(find.byKey(const ValueKey('workbench-library')), findsOneWidget);
    await _done(tester, b);
  });

  testWidgets('a wire goes from pin to pin by taps, with a bend, and undo '
      'and redo put it back exactly', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _newCircuit(b, tester);
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'servo',
      'part': 's1',
      'at': [0, 40],
    });
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'led',
      'part': 'led1',
      'hole': 'e10',
    });
    await _pump(tester, b, id);
    final c = _controller(tester);
    expect(c.pins['s1.signal'], PinState.open);

    await _tapKey(tester, 'workbench-tool-wire');
    await _tapAt(tester, _pin(tester, 's1', 'signal'));
    expect(c.draft?.from, const PinEnd('s1', 'signal'));
    // A tap on empty space is a bend, and a second tap there takes it away.
    final bendAt = _screen(tester, c.layout!.px(const GridPoint(-6, 38)));
    await _tapAt(tester, bendAt);
    expect(c.draft!.bends, [const GridPoint(-6, 38)]);
    await _tapAt(tester, bendAt);
    expect(c.draft!.bends, isEmpty);
    await _tapAt(tester, bendAt);
    await _tapAt(tester, _pin(tester, 'led1', 'anode'));
    expect(c.draft, isNull);
    final w = c.doc!.wires.single;
    expect(w.from, const PinEnd('s1', 'signal'));
    expect(w.to, const PinEnd('led1', 'anode'));
    expect(w.bends, [const GridPoint(-6, 38)]);
    expect(c.pins['s1.signal'], PinState.wired);

    await _tapKey(tester, 'workbench-undo');
    expect(c.doc!.wires, isEmpty);
    expect(c.pins['s1.signal'], PinState.open);
    await _tapKey(tester, 'workbench-redo');
    expect(c.doc!.wires.single.toState(), w.toState());
    await _done(tester, b);
  });

  testWidgets('back cancels a wire being drawn', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _newCircuit(b, tester);
    await _pump(tester, b, id);
    final c = _controller(tester);
    await _tapKey(tester, 'workbench-tool-wire');
    await _tapAt(tester, _screen(tester, c.layout!.holeAt('a5')!));
    expect(c.draft?.from, const HoleEnd('a5'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(c.draft, isNull);
    await _done(tester, b);
  });

  testWidgets('delete takes a part with its wires, and copy and paste '
      'carry the wires between the copied parts', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _newCircuit(b, tester);
    for (final (part, hole) in [('r1', 'e10'), ('led1', 'e20')]) {
      await b.call(tester, 'sim.place', {
        'id': id,
        'kind': part == 'r1' ? 'resistor' : 'led',
        'part': part,
        'hole': hole,
      });
    }
    await b.call(tester, 'sim.wire', {
      'id': id,
      'from': 'r1.b',
      'to': 'led1.anode',
    });
    await b.call(tester, 'sim.wire', {
      'id': id,
      'from': 'board.D9',
      'to': 'r1.a',
    });
    await _pump(tester, b, id);
    final c = _controller(tester);

    // Select both with a box: long press on empty space, then drag.
    final l = c.layout!;
    final from = _screen(
      tester,
      l.px(const GridPoint(-0, 7)) - const Offset(20, 0),
    );
    final to = _screen(tester, l.px(const GridPoint(17, 24)));
    final g = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 600));
    await g.moveTo(to);
    await tester.pump();
    await g.up();
    await _settle(tester);
    expect(c.selected, {'r1', 'led1'});

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await _settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await _settle(tester);
    expect(c.doc!.parts.map((p) => p.id), ['r1', 'led1', 'r2', 'led2']);
    expect(c.selected, {'r2', 'led2'});
    // The wire between the two came along; the one to the board did not.
    expect(
      c.doc!.wires.where(
        (w) =>
            w.from == const PinEnd('r2', 'b') &&
            w.to == const PinEnd('led2', 'anode'),
      ),
      hasLength(1),
    );
    expect(c.doc!.wires, hasLength(3));

    await _tapAt(tester, _body(tester, 'r1'));
    expect(c.selected, {'r1'});
    await _tapKey(tester, 'workbench-bar-delete');
    expect(c.doc!.part('r1'), isNull);
    expect(
      c.doc!.wires.where(
        (w) => w.ends.any((e) => e is PinEnd && e.part == 'r1'),
      ),
      isEmpty,
    );
    await _done(tester, b);
  });

  testWidgets('seated pins ring green and open pins red, and the bench says '
      'which pins are open', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _newCircuit(b, tester);
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'led',
      'part': 'led1',
      'hole': 'e10',
    });
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'led',
      'part': 'led2',
      'at': [-10, 40],
    });
    await _pump(tester, b, id);
    final c = _controller(tester);
    expect(c.pins['led1.anode'], PinState.seated);
    expect(c.pins['led2.anode'], PinState.open);
    final label = tester
        .getSemantics(find.byKey(const ValueKey('workbench-canvas')))
        .label;
    // Pins read as a person names them, never as engine ids.
    expect(label, contains('Open pins: LED 2 anode, LED 2 cathode'));
    expect(label, isNot(contains('led2')));
    final painter = tester
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byType(WorkbenchCanvas),
            matching: find.byType(CustomPaint),
          ),
        )
        .map((w) => w.painter)
        .whereType<WorkbenchPainter>()
        .firstWhere((p) => p.marks);
    final recorder = PictureRecorderProbe();
    painter.paint(recorder.canvas, const Size(800, 600));
    expect(
      recorder.colours,
      contains(WorkbenchPainter.seatedColour.toARGB32()),
    );
    expect(recorder.colours, contains(WorkbenchPainter.openColour.toARGB32()));
    await _done(tester, b);
  });

  testWidgets('a property takes SI values, x10 and /10', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _newCircuit(b, tester);
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'resistor',
      'part': 'r1',
      'hole': 'e10',
      'props': {'ohms': 220},
    });
    await _pump(tester, b, id);
    final c = _controller(tester);
    await _tapAt(tester, _body(tester, 'r1'));
    await _tapKey(tester, 'workbench-bar-props');
    await tester.enterText(
      find.byKey(const ValueKey('workbench-prop-ohms-text')),
      '4k7',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    expect(c.doc!.part('r1')!.props['ohms'], 4700);
    await _tapKey(tester, 'workbench-prop-ohms-up');
    expect(c.doc!.part('r1')!.props['ohms'], 47000);
    await _tapKey(tester, 'workbench-prop-ohms-down');
    await _tapKey(tester, 'workbench-prop-ohms-down');
    expect(c.doc!.part('r1')!.props['ohms'], 470);
    await _done(tester, b);
  });

  testWidgets('a value changed while the circuit runs goes to the run as it '
      'goes, and so does its undo', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _newCircuit(b, tester);
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'resistor',
      'part': 'r1',
      'hole': 'e10',
      'props': {'ohms': 220},
    });
    await _pump(tester, b, id);
    final c = _controller(tester);
    final sim = c.sim!;
    await _tapKey(tester, 'sim-run');
    await _settle(tester);
    final ran = sim.timeNs;
    expect(ran, greaterThan(0));

    // The engine answers outside fake time, so the edit is not awaited.
    unawaited(c.setProp('r1', 'ohms', 4700));
    await _settle(tester);
    // The same run, still going, with the new value: not a fresh start.
    expect(c.sim, same(sim));
    expect(sim.timeNs, greaterThan(ran));
    expect(sim.parts['r1']!['ohms'], 4700);

    await _tapKey(tester, 'workbench-undo');
    expect(c.doc!.part('r1')!.props['ohms'], 220);
    expect(c.sim, same(sim));
    expect(sim.parts['r1']!['ohms'], 220);
    await _done(tester, b);
  });

  testWidgets('a circuit built on the bench runs a lesson\'s program and '
      'its LED lights', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _newCircuit(b, tester);
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'resistor',
      'part': 'r1',
      'hole': 'e10',
      'props': {'ohms': 220},
    });
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'led',
      'part': 'led1',
      'hole': 'a14',
    });
    await b.call(tester, 'sim.wire', {
      'id': id,
      'from': 'board.D9',
      'to': 'a10',
    });
    await b.call(tester, 'sim.wire', {
      'id': id,
      'from': 'b15',
      'to': 'board.GND',
    });
    await b.call(tester, 'sim.program', {'id': id, 'lesson': 'uno-02'});
    await _pump(tester, b, id);
    final c = _controller(tester);
    expect(c.program.hex, isNotNull);
    await tester.tap(find.byKey(const ValueKey('sim-run')));
    var lit = 0.0;
    for (var i = 0; i < 200 && lit < 0.2; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 17));
      lit = (c.sim!.parts['led1']?['brightness'] as num?)?.toDouble() ?? 0;
    }
    expect(lit, greaterThan(0.2));
    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await _done(tester, b);
  });

  testWidgets('every edit is saved: the bench opens again as it was after '
      'the engine restarts', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _newCircuit(b, tester);
    await _pump(tester, b, id);
    await _placeFromLibrary(tester, 'button');
    await _placeFromLibrary(tester, 'led');
    final c = _controller(tester);
    final saved = c.doc!.toState();
    await tester.pumpWidget(const SizedBox());
    await _settle(tester, rounds: 2);
    final home = b.home;
    await b.close(tester, delete: false);

    final again = _Bench();
    await again.open(tester, at: home);
    await _pump(tester, again, id);
    expect(_controller(tester).doc!.toState(), saved);
    await _done(tester, again);
  });

  testWidgets('every part in the library places, is named as a person '
      'names it, and the circuit still runs', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _newCircuit(b, tester);
    await _pump(tester, b, id);
    // Every kind the simulator models is in the library.
    expect(
      {for (final e in libraryEntries) e.kind},
      {for (final k in partKinds) k.id},
    );
    final c = _controller(tester);
    for (final e in libraryEntries) {
      if (find.byKey(const ValueKey('workbench-library')).evaluate().isEmpty) {
        final add = find.byKey(const ValueKey('workbench-bar-add'));
        await _tapKey(
          tester,
          add.evaluate().isEmpty ? 'workbench-add' : 'workbench-bar-add',
        );
      }
      // Found by search, as a long list scrolls the rest out of view.
      await tester.enterText(
        find.byKey(const ValueKey('workbench-library-search')),
        e.name,
      );
      await _settle(tester, rounds: 2);
      await _tapKey(tester, 'workbench-part-${e.kind}');
      expect(c.error, isNull, reason: e.kind);
      final placed = c.selected.single;
      expect(c.doc!.part(placed)!.kind, e.kind);
      final bar = tester.widget<Text>(
        find.byKey(const ValueKey('workbench-selection')),
      );
      expect(bar.data, isNot(contains(placed)), reason: e.kind);
    }
    expect(c.doc!.parts, hasLength(libraryEntries.length));
    expect(c.sim, isNotNull);
    expect(c.sim!.error, isNull);
    await _done(tester, b);
  });

  testWidgets('an LED with no resistor shows its problem over the bench, '
      'named as a person names it, and Show opens the tools', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _newCircuit(b, tester);
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'led',
      'part': 'led1',
      'hole': 'e10',
    });
    await b.call(tester, 'sim.wire', {
      'id': id,
      'from': 'board.D2',
      'to': 'a10',
    });
    await b.call(tester, 'sim.wire', {
      'id': id,
      'from': 'a11',
      'to': 'board.GND',
    });
    await b.call(tester, 'sim.program', {
      'id': id,
      'hex': File('assets/samples/blink/uno.hex').readAsStringSync(),
    });
    await _pump(tester, b, id);
    expect(find.byKey(const ValueKey('workbench-problems')), findsNothing);
    await _tapKey(tester, 'sim-run');
    await _settle(tester, rounds: 60);
    final strip = find.byKey(const ValueKey('workbench-problems'));
    expect(strip, findsOneWidget);
    expect(
      find.descendant(of: strip, matching: find.textContaining('LED 1')),
      findsWidgets,
    );
    expect(
      find.descendant(of: strip, matching: find.textContaining('led1')),
      findsNothing,
    );
    await tester.tap(find.descendant(of: strip, matching: find.text('Show')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('workbench-tools-panel')), findsOneWidget);
    expect(strip, findsNothing);
    expect(find.byKey(const ValueKey('sim-problems')), findsOneWidget);

    // With the meter on, a tap on the bench reads, never selects.
    await tester.ensureVisible(
      find.byKey(const ValueKey('workbench-tool-meter')),
    );
    await _tapKey(tester, 'workbench-tool-meter');
    final c = _controller(tester);
    await _tapAt(tester, _pin(tester, 'led1', 'anode'));
    expect(c.sim!.probe, isA<NetProbe>());
    expect(c.selected, isEmpty);
    expect(c.draft, isNull);
    expect(find.text('Voltage on D2'), findsOneWidget);
    await _done(tester, b);
  });

  testWidgets('a full board warns when power relies on crossing its split, '
      'its rails switch to end to end, and touch and Show connections light '
      'what is joined', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final r = await b.call(tester, 'sim.new', {
      'name': 'Full',
      'board': 'uno',
      'breadboard': 'full',
    });
    final id = '${(r['circuit'] as Map)['id']}';
    for (final w in [
      {'from': 'board.5V', 'to': 'w5', 'color': 'red'},
      {'from': 'w40', 'to': 'a40', 'color': 'red'},
    ]) {
      await b.call(tester, 'sim.wire', {'id': id, ...w});
    }
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'led',
      'part': 'led1',
      'hole': 'e40',
    });
    await _pump(tester, b, id);
    expect(
      find.byKey(const ValueKey('workbench-wiring-warning')),
      findsOneWidget,
    );
    WorkbenchBackPainter back() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<WorkbenchBackPainter>()
        .firstWhere((p) => p.board);

    // A finger on a hole lights every hole on its net, across the wire.
    final c = _controller(tester);
    final hole = _screen(tester, c.layout!.holeAt('c40')!);
    final g = await tester.startGesture(hole);
    await tester.pump();
    expect(back().litHoles, containsAll(['a40', 'e40', 'w40', 'w63']));
    expect(back().litHoles, isNot(contains('w5')));
    await g.up();
    await _settle(tester);

    await _tapKey(tester, 'workbench-more');
    await _tapKey(tester, 'workbench-more-connections');
    expect(back().netTints, isNotNull);
    expect(back().netTints!['w5'], isNot(back().netTints!['w40']));

    await _tapKey(tester, 'workbench-more');
    await _tapKey(tester, 'workbench-more-rails');
    expect(c.doc!.bb.split, isFalse);
    expect(
      find.byKey(const ValueKey('workbench-wiring-warning')),
      findsNothing,
    );
    expect(back().netTints!['w5'], back().netTints!['w40']);
    await _done(tester, b);
  });

  test('a library search puts the part whose name starts with it first', () {
    expect(searchLibrary('resistor').first.kind, 'resistor');
    expect(searchLibrary('button').first.kind, 'button');
    expect(searchLibrary('light').map((e) => e.kind).take(2), [
      'light_sensor',
      'led',
    ]);
    expect(searchLibrary('nothing like it'), isEmpty);
  });

  testWidgets('keys typed into the library search never edit the bench, and '
      'a hole under an LED\'s dome still starts a wire', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _newCircuit(b, tester);
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'led',
      'part': 'led1',
      'hole': 'a8',
    });
    await _pump(tester, b, id);
    final c = _controller(tester);
    await _tapKey(tester, 'workbench-add');
    await _tapAt(tester, _body(tester, 'led1'));
    expect(c.selected, {'led1'});
    await tester.tap(find.byKey(const ValueKey('workbench-library-search')));
    await _settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await _settle(tester);
    expect(c.doc!.part('led1'), isNotNull);
    await _tapKey(tester, 'workbench-library-close');

    // b9 sits under the dome, which stands over the next row.
    final b9 = c.layout!.holeAt('b9')!;
    expect(
      c.layout!.parts.single.body.contains(b9),
      isTrue,
      reason: 'the test needs the hole under the body',
    );
    await _tapKey(tester, 'workbench-tool-wire');
    await _tapAt(tester, _screen(tester, b9));
    expect(c.draft?.from, const HoleEnd('b9'));
    await _tapAt(tester, _screen(tester, c.layout!.holeAt('b20')!));
    expect(c.doc!.wires.single.from, const HoleEnd('b9'));
    await _done(tester, b);
  });

  testWidgets('a wire to GND is drawn to the board\'s GND pin nearest its '
      'other end', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _newCircuit(b, tester);
    await b.call(tester, 'sim.wire', {
      'id': id,
      'from': 'board.GND',
      'to': 'w3',
    });
    await _pump(tester, b, id);
    final l = _controller(tester).layout!;
    final grounds = [
      for (final p in l.header)
        if (p.pin.label == 'GND') p,
    ];
    expect(grounds.length, greaterThan(1));
    final drawn = l.wires.single.points.first;
    final nearest = grounds.reduce(
      (x, y) =>
          (x.at - l.holeAt('w3')!).distance <= (y.at - l.holeAt('w3')!).distance
          ? x
          : y,
    );
    expect(drawn, nearest.at);
    await _done(tester, b);
  });

  testWidgets('New on the list opens the bench straight away as Circuit 1, '
      'then Circuit 2 on the board used last, and the bench renames it '
      'and changes its board', (tester) async {
    final b = _Bench();
    await b.open(tester);
    tester.view.physicalSize = const Size(1280, 2856);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineConnectionProvider.overrideWithValue(b.client),
          workbenchSimHostProvider.overrideWithValue(LocalSimHost.new),
        ],
        child: MaterialApp(
          theme: omniTheme(),
          scaffoldMessengerKey: messengerKey,
          home: const WorkbenchListPage(),
        ),
      ),
    );
    await _settle(tester);
    expect(find.byKey(const ValueKey('workbench-none')), findsOneWidget);
    await _tapKey(tester, 'workbench-new-empty');
    // No name or board to give first: the bench is open.
    expect(find.byType(WorkbenchPage), findsOneWidget);
    expect(_controller(tester).name, 'Circuit 1');
    expect(_controller(tester).doc!.board, 'uno');

    // The board is one tap away on the bench, as an edit undo takes back.
    await _tapKey(tester, 'workbench-more');
    await _tapKey(tester, 'workbench-more-board');
    await _tapKey(tester, 'workbench-board-nano');
    expect(_controller(tester).doc!.board, 'nano');
    await _tapKey(tester, 'workbench-more');
    await _tapKey(tester, 'workbench-more-rename');
    await tester.enterText(find.byKey(const ValueKey('prompt-field')), 'Mine');
    await _tapKey(tester, 'prompt-save');
    expect(_controller(tester).name, 'Mine');

    await tester.pageBack();
    await _settle(tester);
    await _tapKey(tester, 'workbench-new');
    expect(_controller(tester).name, 'Circuit 1');
    expect(_controller(tester).doc!.board, 'nano');
    expect(tester.takeException(), isNull);
    await _done(tester, b);
  });

  testWidgets('every lesson and every sample opens on the workbench', (
    tester,
  ) async {
    final b = _Bench();
    await b.open(tester);
    final lessons = await b.call(tester, 'learn.list');
    final ids = [
      for (final t in lessons['tracks'] as List)
        for (final l in (t as Map)['lessons'] as List) '${(l as Map)['id']}',
    ];
    expect(ids.length, greaterThan(20));
    final samples = [
      for (final d in Directory(
        'assets/samples',
      ).listSync().whereType<Directory>())
        if (File('${d.path}/circuit.yaml').existsSync()) d,
    ];
    expect(samples.length, greaterThan(15));
    final circuits = <(String, int)>[];
    for (final l in ids) {
      final r = await b.call(tester, 'sim.new', {'lesson': l});
      final view = r['circuit'] as Map;
      circuits.add((
        '${view['id']}',
        ((view['doc'] as Map)['parts'] as List).length,
      ));
    }
    for (final s in samples) {
      final text = File('${s.path}/circuit.yaml').readAsStringSync();
      final r = await b.call(tester, 'sim.new', {
        'circuit': text,
        'name': s.path.split('/').last,
      });
      final view = r['circuit'] as Map;
      circuits.add((
        '${view['id']}',
        ((view['doc'] as Map)['parts'] as List).length,
      ));
    }
    for (final (id, parts) in circuits) {
      await _pump(tester, b, id, size: const Size(412, 915));
      final c = _controller(tester);
      expect(c.ready, isTrue, reason: id);
      expect(c.layout!.parts, hasLength(parts), reason: id);
      expect(tester.takeException(), isNull, reason: id);
      await tester.pumpWidget(const SizedBox());
      await _settle(tester, rounds: 1);
    }
    await b.close(tester);
  });
}

/// A canvas that records the colours of the circles drawn on it.
class PictureRecorderProbe {
  final colours = <int>{};
  late final Canvas canvas = _RecordingCanvas(colours);
}

class _RecordingCanvas implements Canvas {
  _RecordingCanvas(this.colours);

  final Set<int> colours;

  @override
  void drawCircle(Offset c, double radius, Paint paint) =>
      colours.add(paint.color.toARGB32());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
