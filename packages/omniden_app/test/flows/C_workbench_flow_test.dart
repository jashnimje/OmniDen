// ignore_for_file: file_names
// The workbench on the real app shell and a real engine: from Make to a new
// circuit, placing a part from the library, wiring it by taps, undo and
// redo, a program, running it, the meter, the problems banner, then rename
// and delete. A person's journey through the Move and Wire tools: building
// from empty, a tap that makes nothing, rewiring an end by its handle, moving
// a part, undo that says what it undid, and editing while it runs. Layers:
// turning a resistor off puts its LED out, hiding the wires, a locked
// board that will not drag, and a group that moves as one. And on a full
// board, the rails toggle and Show connections. A diagram.json file from an
// online simulator, imported with its warnings and exported back.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/automations/share_automation.dart'
    show pickSharedFileProvider, shareOutProvider;
import 'package:omniden_app/ui/simulator/breadboard_layout.dart' show pitch;
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/workbench/workbench_canvas.dart';
import 'package:omniden_app/ui/workbench/workbench_controller.dart';
import 'package:omniden_app/ui/workbench/workbench_list_page.dart';
import 'package:omniden_sim/omniden_sim.dart';

import 'C_harness.dart';

WorkbenchController _c(WidgetTester tester) => (tester.state(
  find.byType(WorkbenchCanvas),
) as WorkbenchCanvasState).widget.controller;

/// Where drawing point [at] is on the screen.
Offset _screen(WidgetTester tester, Offset at) =>
    tester.getTopLeft(find.byType(WorkbenchCanvas)) +
    (tester.state(find.byType(WorkbenchCanvas)) as WorkbenchCanvasState)
        .toScreen(at);

Offset _hole(WidgetTester tester, String hole) =>
    _screen(tester, _c(tester).layout!.holeAt(hole)!);

Offset _pad(WidgetTester tester, String label) => _screen(
  tester,
  _c(tester).layout!.header.firstWhere((p) => p.pin.label == label).at,
);

/// A point on the bench, on screen, where [ok] holds of what is under it.
Offset _onBench(WidgetTester tester, bool Function(CanvasHit hit) ok) {
  final s = tester.state(find.byType(WorkbenchCanvas)) as WorkbenchCanvasState;
  final r = tester.getRect(find.byType(WorkbenchCanvas));
  for (var y = 12.0; y < r.height - 12; y += 6) {
    for (var x = 12.0; x < r.width - 12; x += 6) {
      if (ok(s.hitAt(s.toDrawing(Offset(x, y))))) {
        return r.topLeft + Offset(x, y);
      }
    }
  }
  fail('no point on the bench fits');
}

Future<void> _tapAt(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await settle(tester);
}

/// Waits for the engine until [ok] holds.
Future<void> _wait(WidgetTester tester, bool Function() ok) async {
  for (var i = 0; i < 60 && !ok(); i++) {
    await settle(tester, rounds: 2);
  }
  expect(ok(), isTrue);
}

/// Make, then the workbench list, then New circuit.
Future<void> _newCircuit(WidgetTester tester) async {
  await openTab(tester, 'Make');
  await tapKey(tester, 'make-workbench');
  await until(tester, find.byType(WorkbenchListPage));
  await tapKey(tester, 'workbench-new-empty', rounds: 20);
  await until(tester, find.byType(WorkbenchCanvas), rounds: 120);
  await _wait(tester, () => _c(tester).ready);
}

void main() {
  testWidgets('a new circuit through placing, wiring, undo and redo, a '
      'program, running, the meter and the problems banner, to rename and '
      'delete', (tester) async {
    final app = FlowApp();
    await app.open(tester);
    await app.pump(tester, size: const Size(900, 1400));
    await _newCircuit(tester);
    final c = _c(tester);

    // Place an LED from the library: it lands seated and selected.
    await tapKey(tester, 'workbench-add');
    await tapKey(tester, 'workbench-part-led', rounds: 20);
    await _wait(tester, () => c.doc?.part('led1') != null);
    expect(c.selected, {'led1'});
    expect(c.pins['led1.anode'], PinState.seated);
    final seats = c.doc!.seatsOf(c.doc!.part('led1')!);
    String strip(String hole) => 'a${hole.substring(1)}';
    if (byKey('workbench-library-close').evaluate().isNotEmpty) {
      await tapKey(tester, 'workbench-library-close');
    }

    // Wire pin 2 to the anode's strip and the cathode's strip to GND, with
    // no resistor, by tapping one end and then the other in the Wire tool.
    await tapKey(tester, 'workbench-tool-wire');
    await _tapAt(tester, _pad(tester, 'pin 2'));
    expect(c.draft, isNotNull);
    await _tapAt(tester, _hole(tester, strip(seats['anode']!)));
    await _wait(tester, () => c.doc!.wires.length == 1);
    await _tapAt(tester, _hole(tester, strip(seats['cathode']!)));
    await _tapAt(tester, _pad(tester, 'GND'));
    await _wait(tester, () => c.doc!.wires.length == 2);
    expect(c.pins['led1.anode'], PinState.seated);

    // Undo takes the last wire away, and redo puts it back exactly.
    final last = c.doc!.wires.last.toState();
    await tapKey(tester, 'workbench-undo');
    await _wait(tester, () => c.doc!.wires.length == 1);
    await tapKey(tester, 'workbench-redo');
    await _wait(tester, () => c.doc!.wires.length == 2);
    expect(c.doc!.wires.last.toState(), last);

    // The blink sample as the program, then Run: the LED with no resistor
    // shows its problem over the bench.
    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-program');
    await tapKey(
      tester,
      'workbench-program-sample-blink',
      scrollable: find
          .descendant(
            of: byKey('workbench-program-sheet'),
            matching: find.byType(Scrollable),
          )
          .first,
      rounds: 30,
    );
    await _wait(tester, () => c.program.hex != null);
    await settle(tester, rounds: 20);
    await tapKey(tester, 'sim-run');
    await until(tester, byKey('workbench-problems'), rounds: 200);
    expect(
      find.descendant(
        of: byKey('workbench-problems'),
        matching: find.textContaining('LED 1'),
      ),
      findsWidgets,
    );

    // Show opens the tools, and the meter picks the LED from its chips.
    await tester.tap(
      find.descendant(
        of: byKey('workbench-problems'),
        matching: find.text('Show'),
      ),
    );
    await settle(tester);
    expect(byKey('workbench-tools-panel'), findsOneWidget);
    await tapKey(tester, 'workbench-tool-meter');
    await tapKey(tester, 'workbench-meter-led1');
    expect(
      tester.widget<OmniFilterChip>(byKey('workbench-meter-led1')).selected,
      isTrue,
    );
    expect(c.sim!.probe, isNotNull);
    // Leaving the tools turns the meter off.
    await systemBack(tester);
    expect(byKey('workbench-tools-panel'), findsNothing);
    expect(c.sim!.probe, isNull);

    // Rename from the bench's More menu.
    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-rename');
    await tester.enterText(byKey('prompt-field'), 'Bare LED');
    await tapKey(tester, 'prompt-save', rounds: 20);
    await _wait(tester, () => c.name == 'Bare LED');

    // Back to the list, where it is listed, and Delete removes it.
    await systemBack(tester);
    await until(tester, find.byType(WorkbenchListPage));
    await until(tester, find.text('Bare LED'));
    final id =
        '${((await app.call(tester, 'sim.list'))['circuits']! as List).cast<Map>().single['id']}';
    await tapKey(tester, 'workbench-circuit-more-$id');
    await tester.pumpAndSettle();
    await tester.tap(byKey('workbench-circuit-delete'));
    await settle(tester);
    await tapKey(tester, 'confirm', rounds: 20);
    await until(tester, byKey('workbench-none'));
    expect((await app.call(tester, 'sim.list'))['circuits'], isEmpty);
    await app.close(tester);
  });

  testWidgets('a person builds a circuit from empty with the Move and Wire '
      'tools, rewires an end by its handle, moves a part, undoes, runs it and '
      'changes a value while it runs', (tester) async {
    final app = FlowApp();
    await app.open(tester);
    await app.pump(tester, size: const Size(900, 1400));
    await _newCircuit(tester);
    final c = _c(tester);
    final s =
        tester.state(find.byType(WorkbenchCanvas)) as WorkbenchCanvasState;

    // Two parts from the library, each seated where it lands.
    await tapKey(tester, 'workbench-add');
    await tapKey(tester, 'workbench-part-led', rounds: 20);
    await _wait(tester, () => c.doc?.part('led1') != null);
    await tapKey(
      tester,
      'workbench-part-resistor',
      scrollable: find
          .descendant(
            of: byKey('workbench-library'),
            matching: find.byType(Scrollable),
          )
          // The list's, after the search field's own.
          .last,
      rounds: 20,
    );
    await _wait(tester, () => c.doc?.part('r1') != null);
    if (byKey('workbench-library-close').evaluate().isNotEmpty) {
      await tapKey(tester, 'workbench-library-close');
    }
    final led = c.doc!.seatsOf(c.doc!.part('led1')!);
    final r = c.doc!.seatsOf(c.doc!.part('r1')!);
    String free(String hole) =>
        (hole.startsWith('a') ? 'b' : 'a') + hole.substring(1);

    // In Move, a tap on a free hole lets go and makes nothing.
    await _tapAt(tester, _hole(tester, free(r['a']!)));
    expect(c.draft, isNull);
    expect(c.doc!.wires, isEmpty);

    // The Wire tool: D9 to the resistor, the resistor to the anode, the
    // cathode to GND. Each finger down says what it would join first.
    await tapKey(tester, 'workbench-tool-wire');
    for (final (from, to) in [
      (_pad(tester, 'pin 9'), _hole(tester, free(r['a']!))),
      (_hole(tester, free(r['b']!)), _hole(tester, free(led['anode']!))),
      (_hole(tester, free(led['cathode']!)), _pad(tester, 'GND')),
    ]) {
      await _tapAt(tester, from);
      expect(c.draft, isNotNull);
      final g = await tester.startGesture(to);
      await tester.pump();
      expect(byKey('workbench-drag-note'), findsOneWidget);
      await g.up();
      await settle(tester);
    }
    await _wait(tester, () => c.doc!.wires.length == 3);
    expect(c.draft, isNull);

    // Back to Move: select the ground wire and move its hole end by its
    // handle to the next hole in the same strip.
    await tapKey(tester, 'workbench-tool-move');
    final ground = c.doc!.wires.last;
    final run = c.layout!.wires.firstWhere((w) => w.id == ground.id);
    await _tapAt(
      tester,
      _onBench(tester, (h) => h is WireHit && h.id == ground.id),
    );
    expect(c.selectedWire, ground.id);
    final hole = (ground.from as HoleEnd).hole;
    final next = 'c${hole.substring(1)}';
    final g = await tester.startGesture(_screen(tester, run.points.first));
    for (var i = 1; i <= 6; i++) {
      await g.moveTo(
        Offset.lerp(
          _screen(tester, run.points.first),
          _hole(tester, next),
          i / 6,
        )!,
      );
      await tester.pump();
    }
    await g.up();
    await _wait(tester, () => c.doc!.wire(ground.id)!.from == HoleEnd(next));

    // Undo says what it undid, and Redo puts it back.
    await tapKey(tester, 'workbench-undo', rounds: 20);
    await _wait(tester, () => c.doc!.wire(ground.id)!.from == HoleEnd(hole));
    expect(
      find.textContaining('Undid moving a wire end from hole'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(SnackBarAction, 'Redo'));
    await _wait(tester, () => c.doc!.wire(ground.id)!.from == HoleEnd(next));

    // Moving the LED: its legs land in new strips, a drag never wires.
    final ledAt = c.doc!.part('led1')!.at;
    // Where the LED shows, clear of the wires drawn over it.
    final body = _onBench(tester, (h) => h is PartHit && h.id == 'led1');
    final drag = await tester.startGesture(body);
    for (var i = 1; i <= 6; i++) {
      await drag.moveTo(body + Offset(0, pitch * s.scale * 6 * i / 6));
      await tester.pump();
    }
    await drag.up();
    await _wait(tester, () => c.doc!.part('led1')!.at != ledAt);
    expect(c.doc!.wires, hasLength(3));
    await tapKey(tester, 'workbench-undo', rounds: 20);
    await _wait(tester, () => c.doc!.part('led1')!.at == ledAt);
    expect(find.textContaining('Undid moving LED 1'), findsOneWidget);

    // Run the blink sample, then change the resistor while it runs: the
    // run goes on.
    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-program');
    await tapKey(
      tester,
      'workbench-program-sample-blink',
      scrollable: find
          .descendant(
            of: byKey('workbench-program-sheet'),
            matching: find.byType(Scrollable),
          )
          .first,
      rounds: 30,
    );
    await _wait(tester, () => c.program.hex != null);
    await settle(tester, rounds: 20);
    // A tap on empty space lets go of the LED, so the bar shows the run.
    await _tapAt(
      tester,
      tester.getTopLeft(find.byType(WorkbenchCanvas)) + const Offset(8, 8),
    );
    expect(c.selected, isEmpty);
    await tapKey(tester, 'sim-run');
    final running = c.sim!;
    expect(running.wantsRun, isTrue);
    final rBody = _onBench(tester, (h) => h is PartHit && h.id == 'r1');
    await _tapAt(tester, rBody);
    await tapKey(tester, 'workbench-bar-props');
    await tester.enterText(byKey('workbench-prop-ohms-text'), '470');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _wait(tester, () => c.doc!.part('r1')!.props['ohms'] == 470);
    expect(c.sim, same(running));
    expect(running.wantsRun, isTrue);
    await app.close(tester);
  });

  testWidgets('Layers on a running LED circuit: the resistor turned off puts '
      'the LED out, the wires hide, a locked board will not drag, and a '
      'group moves as one', (tester) async {
    final app = FlowApp();
    await app.open(tester);
    final r = await app.call(tester, 'sim.new', {
      'name': 'Layers',
      'board': 'uno',
    });
    final id = '${(r['circuit']! as Map)['id']}';
    await app.call(tester, 'sim.place', {
      'id': id,
      'kind': 'resistor',
      'part': 'r1',
      'hole': 'e10',
      'props': {'ohms': 220},
    });
    await app.call(tester, 'sim.place', {
      'id': id,
      'kind': 'led',
      'part': 'led1',
      'hole': 'a14',
    });
    await app.call(tester, 'sim.wire', {
      'id': id,
      'from': 'board.D9',
      'to': 'a10',
    });
    await app.call(tester, 'sim.wire', {
      'id': id,
      'from': 'b15',
      'to': 'board.GND',
    });
    await app.call(tester, 'sim.program', {'id': id, 'lesson': 'uno-02'});
    await app.pump(tester, size: const Size(900, 1400));
    await openTab(tester, 'Make');
    await tapKey(tester, 'make-workbench');
    await tapKey(tester, 'workbench-circuit-$id', rounds: 30);
    await until(tester, find.byType(WorkbenchCanvas), rounds: 120);
    final c = _c(tester);
    await _wait(tester, () => c.ready);
    final s =
        tester.state(find.byType(WorkbenchCanvas)) as WorkbenchCanvasState;

    Future<double> brightness() async {
      var lit = 0.0;
      for (var i = 0; i < 100; i++) {
        await settle(tester, rounds: 1);
        final now =
            (c.sim!.parts['led1']?['brightness'] as num?)?.toDouble() ?? 0;
        if (now > lit) lit = now;
      }
      return lit;
    }

    await tapKey(tester, 'sim-run');
    expect(await brightness(), greaterThan(0.2));

    // Turn the resistor off from Layers: the run stops, and the circuit
    // without it leaves the LED dark.
    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-layers');
    await tapKey(tester, 'layers-more-r1');
    await tapKey(tester, 'layers-disable-r1', rounds: 20);
    await _wait(tester, () => c.doc!.part('r1')!.layer.disabled);
    await tester.tap(find.text('Restart with changes'));
    expect(await brightness(), lessThan(0.05));
    await tapKey(tester, 'layers-all');
    await tapKey(tester, 'layers-enable-all', rounds: 20);
    await _wait(tester, () => !c.doc!.part('r1')!.layer.disabled);

    // Hide the wires: still wired, drawn faint.
    await tapKey(tester, 'layers-all');
    await tapKey(tester, 'layers-hide-wires', rounds: 20);
    await _wait(tester, () => c.doc!.wires.every((w) => w.layer.hidden));
    expect(c.doc!.wires, hasLength(2));
    await tapKey(tester, 'layers-all');
    await tapKey(tester, 'layers-show-all', rounds: 20);

    // Lock the board: a drag on it looks around and leaves it.
    await tapKey(tester, 'layers-lock-board', rounds: 20);
    await _wait(tester, () => c.doc!.boardLayer.locked);
    await tapKey(tester, 'layers-close');
    final boardAt = c.doc!.boardAt;
    final on = _onBench(tester, (h) => h is BoardHit);
    final g = await tester.startGesture(on);
    for (var i = 1; i <= 6; i++) {
      await g.moveTo(on + Offset(15.0 * i, 0));
      await tester.pump();
    }
    expect(byKey('workbench-drag-note'), findsOneWidget);
    await g.up();
    await settle(tester, rounds: 20);
    expect(c.doc!.boardAt, boardAt);

    // Group the resistor and the LED, and move them as one.
    await _tapAt(tester, _onBench(tester, (h) => h is PartHit && h.id == 'r1'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await _tapAt(
      tester,
      _onBench(tester, (h) => h is PartHit && h.id == 'led1'),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    expect(c.selected, {'r1', 'led1'});
    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-layers');
    await tapKey(tester, 'layers-more-led1');
    await tapKey(tester, 'layers-group-led1', rounds: 20);
    await _wait(tester, () => c.doc!.part('r1')!.layer.group != null);
    await tapKey(tester, 'layers-close');
    final r1 = c.doc!.part('r1')!.at, led = c.doc!.part('led1')!.at;
    final from = _onBench(tester, (h) => h is PartHit && h.id == 'r1');
    final drag = await tester.startGesture(from);
    for (var i = 1; i <= 6; i++) {
      await drag.moveTo(from + Offset(0, pitch * s.scale * 5 * i / 6));
      await tester.pump();
    }
    await drag.up();
    await _wait(tester, () => c.doc!.part('r1')!.at != r1);
    expect(c.doc!.part('led1')!.at - led, c.doc!.part('r1')!.at - r1);
    c.sim!.pause();
    await app.close(tester);
  });

  testWidgets('the rails toggle joins a full board\'s split rails, and Show '
      'connections tints each net', (tester) async {
    final app = FlowApp();
    await app.open(tester);
    final r = await app.call(tester, 'sim.new', {
      'name': 'Full',
      'board': 'uno',
      'breadboard': 'full',
    });
    final id = '${(r['circuit']! as Map)['id']}';
    for (final w in [
      {'from': 'board.5V', 'to': 'w5', 'color': 'red'},
      {'from': 'w40', 'to': 'a40', 'color': 'red'},
    ]) {
      await app.call(tester, 'sim.wire', {'id': id, ...w});
    }
    await app.call(tester, 'sim.place', {
      'id': id,
      'kind': 'led',
      'part': 'led1',
      'hole': 'e40',
    });
    await app.pump(tester, size: const Size(900, 1400));
    await openTab(tester, 'Make');
    await tapKey(tester, 'make-workbench');
    await tapKey(tester, 'workbench-circuit-$id', rounds: 30);
    await until(tester, find.byType(WorkbenchCanvas), rounds: 120);
    final c = _c(tester);
    await _wait(tester, () => c.ready);
    expect(byKey('workbench-wiring-warning'), findsOneWidget);

    WorkbenchBackPainter back() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<WorkbenchBackPainter>()
        .firstWhere((p) => p.board);
    expect(back().netTints, isNull);
    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-connections');
    expect(back().netTints, isNotNull);
    expect(back().netTints!['w5'], isNot(back().netTints!['w40']));

    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-rails', rounds: 20);
    await _wait(tester, () => c.doc!.bb.split == false);
    expect(byKey('workbench-wiring-warning'), findsNothing);
    expect(back().netTints!['w5'], back().netTints!['w40']);
    final saved = await app.call(tester, 'sim.save', {'id': id});
    expect('${saved['text']}', contains('continuous'));
    await app.close(tester);
  });

  testWidgets('a diagram.json from an online simulator: imported from a '
      'file, its warnings read before it opens, and exported back', (
    tester,
  ) async {
    final diagram = jsonEncode({
      'version': 1,
      'author': 'A Learner',
      'editor': 'wokwi',
      'parts': [
        {'type': 'wokwi-arduino-uno', 'id': 'uno', 'top': 160, 'left': 0},
        {'type': 'wokwi-led', 'id': 'led1', 'left': 100, 'top': 50},
        {'type': 'wokwi-ky-040', 'id': 'enc1', 'left': 200, 'top': 0},
      ],
      'connections': [
        ['led1:A', 'uno:13', 'green', <Object?>[]],
        ['led1:C', 'uno:GND.1', 'black', <Object?>[]],
        ['enc1:CLK', 'uno:2', 'green', <Object?>[]],
      ],
    });
    String? sharedText;
    final app = FlowApp();
    await app.open(tester);
    await app.pump(
      tester,
      size: const Size(900, 1400),
      extra: [
        pickSharedFileProvider.overrideWithValue(() async => diagram),
        shareOutProvider.overrideWithValue(({
          required fileName,
          required text,
          required asFile,
          required subject,
        }) async {
          sharedText = text;
        }),
      ],
    );
    await _newCircuit(tester);
    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-import');
    await tapKey(tester, 'diagram-import-pick');
    await tapKey(tester, 'diagram-import-commit', rounds: 20);
    await until(tester, byKey('diagram-import-open'));
    expect(
      find.textContaining('No model yet for wokwi-ky-040'),
      findsOneWidget,
    );
    await tapKey(tester, 'diagram-import-open', rounds: 20);
    await _wait(
      tester,
      () => _c(tester).ready && _c(tester).doc?.part('enc1') != null,
    );
    expect(_c(tester).doc!.part('led1')!.kind, 'led');

    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-export', rounds: 20);
    expect(jsonDecode(sharedText!), jsonDecode(diagram));
    final list = await app.call(tester, 'sim.list');
    expect((list['circuits'] as List).length, 2);
    await app.close(tester);
  });
}
