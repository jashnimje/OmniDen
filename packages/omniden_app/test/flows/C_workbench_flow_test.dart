// ignore_for_file: file_names
// The workbench on the real app shell and a real engine: from Make to a new
// circuit, placing a part from the library, wiring it by taps, undo and
// redo, a program, running it, the meter, the problems banner, then rename
// and delete. And on a full board, the rails toggle and Show connections.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
    // no resistor, by tapping one end and then the other.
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
        .single;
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
}
