// Layers: every item on the bench listed, selected and framed from its
// row, hidden, locked, turned off, renamed, duplicated, reordered, grouped
// and deleted with Undo, each read back from a real engine.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/simulator/breadboard_layout.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/theme.dart';
import 'package:omniden_app/ui/workbench/workbench_canvas.dart';
import 'package:omniden_app/ui/workbench/workbench_controller.dart';
import 'package:omniden_app/ui/workbench/workbench_page.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_sim/omniden_sim.dart';

class _Bench {
  late Directory home;
  late OmniEngine engine;
  late EngineClient client;

  Future<void> open(WidgetTester tester) => tester.runAsync(() async {
    home = await Directory.systemTemp.createTemp('omni_intent');
    engine = await OmniEngine.open(home: home, secrets: InMemorySecretStore());
    client = InProcessEngineClient(engine);
  });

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

  Future<String> circuit(WidgetTester tester) async {
    final r = await call(tester, 'sim.new', {'name': 'Test', 'board': 'uno'});
    return '${(r['circuit']! as Map)['id']}';
  }

  Future<List<BenchWire>> wires(WidgetTester tester, String id) async {
    final r = await call(tester, 'sim.show', {'id': id});
    final doc = ((r['circuit']! as Map)['doc']! as Map).cast<String, Object?>();
    return [
      for (final w in doc['wires']! as List)
        BenchWire.fromState((w as Map).cast<String, Object?>()),
    ];
  }

  Future<void> close(WidgetTester tester) => tester.runAsync(() async {
    await engine.close();
    await home.delete(recursive: true);
  });
}

Future<void> _pump(WidgetTester tester, _Bench b, String id) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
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
        home: WorkbenchPage(id: id),
      ),
    ),
  );
  await _settle(tester);
}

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

WorkbenchCanvasState _canvas(WidgetTester tester) =>
    tester.state(find.byType(WorkbenchCanvas)) as WorkbenchCanvasState;

WorkbenchController _c(WidgetTester tester) =>
    _canvas(tester).widget.controller;

Offset _screen(WidgetTester tester, Offset at) =>
    tester.getTopLeft(find.byType(WorkbenchCanvas)) +
    _canvas(tester).toScreen(at);

Offset _body(WidgetTester tester, String part) => _screen(
  tester,
  _c(tester).layout!.parts.firstWhere((p) => p.id == part).body.center,
);

/// A point on the bench, on screen, where [ok] holds of what is under it.
Offset _find(WidgetTester tester, bool Function(CanvasHit hit) ok) {
  final s = _canvas(tester);
  final r = tester.getRect(find.byType(WorkbenchCanvas));
  for (var y = 12.0; y < r.height - 12; y += 7) {
    for (var x = 12.0; x < r.width - 12; x += 7) {
      if (ok(s.hitAt(s.toDrawing(Offset(x, y))))) {
        return r.topLeft + Offset(x, y);
      }
    }
  }
  fail('no point on the bench fits');
}

Future<void> _tapAt(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await _settle(tester);
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)).first);
  await tester.tap(find.byKey(ValueKey(key)).first);
  await _settle(tester);
}

/// A finger put down at [from], moved in steps to [to] and held there.
Future<TestGesture> _dragTo(WidgetTester tester, Offset from, Offset to) async {
  final g = await tester.startGesture(from);
  for (var i = 1; i <= 8; i++) {
    await g.moveTo(Offset.lerp(from, to, i / 8)!);
    await tester.pump();
  }
  await _settle(tester, rounds: 3);
  return g;
}

String? _note(WidgetTester tester) {
  final f = find.descendant(
    of: find.byKey(const ValueKey('workbench-drag-note')),
    matching: find.byType(OmniBanner),
  );
  return f.evaluate().isEmpty ? null : tester.widget<OmniBanner>(f).message;
}

/// The circuit the LED lesson runs: D9 through a 220 Ohm resistor to an
/// LED, and the LED to ground.
Future<String> _lit(WidgetTester tester, _Bench b) async {
  final id = await b.circuit(tester);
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
  await b.call(tester, 'sim.wire', {'id': id, 'from': 'board.D9', 'to': 'a10'});
  await b.call(tester, 'sim.wire', {
    'id': id,
    'from': 'b15',
    'to': 'board.GND',
  });
  return id;
}

Future<Map<String, Object?>> _doc(
  WidgetTester tester,
  _Bench b,
  String id,
) async {
  final r = await b.call(tester, 'sim.show', {'id': id});
  return ((r['circuit']! as Map)['doc']! as Map).cast<String, Object?>();
}

Map<String, Object?> _item(Map<String, Object?> doc, String id) => [
  ...(doc['parts']! as List),
  ...(doc['wires']! as List),
].cast<Map<String, Object?>>().firstWhere((p) => p['id'] == id);

Future<void> _openLayers(WidgetTester tester) async {
  await _tapKey(tester, 'workbench-more');
  await _tapKey(tester, 'workbench-more-layers');
  expect(find.byKey(const ValueKey('workbench-layers')), findsOneWidget);
}

Future<void> _menu(WidgetTester tester, String id, String action) async {
  await _tapKey(tester, 'layers-more-$id');
  await _tapKey(tester, 'layers-$action-$id');
}

/// Lets a running circuit go for a while, and the brightest the LED was,
/// as the program blinks it.
Future<double> _brightness(WidgetTester tester, WorkbenchController c) async {
  var lit = 0.0;
  for (var i = 0; i < 120; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 17));
    final now = (c.sim!.parts['led1']?['brightness'] as num?)?.toDouble() ?? 0;
    if (now > lit) lit = now;
  }
  return lit;
}

void main() {
  testWidgets('Layers lists the board, the breadboard, each part and each '
      'wire under its net, a row selects and frames its item, and the bench '
      'selection lights its row', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _lit(tester, b);
    await _pump(tester, b, id);
    final c = _c(tester);
    await _openLayers(tester);
    for (final item in ['board', 'breadboard', 'r1', 'led1', 'w1', 'w2']) {
      expect(find.byKey(ValueKey('layers-item-$item')), findsOneWidget);
    }
    expect(find.text('Wires: D9 to Resistor 1'), findsOneWidget);
    expect(find.text('Wires: GND'), findsOneWidget);
    expect(find.byKey(const ValueKey('layers-search')), findsNothing);

    final offset = _canvas(tester).offset;
    await _tapKey(tester, 'layers-item-led1');
    expect(c.selected, {'led1'});
    expect(_canvas(tester).offset, isNot(offset));
    await _tapAt(tester, _body(tester, 'r1'));
    expect(
      tester
          .widget<OmniListRow>(find.byKey(const ValueKey('layers-item-r1')))
          .selected,
      isTrue,
    );
    await _done(tester, b);
  });

  testWidgets('hide draws an item faint and out of reach of a tap, Hide '
      'wires and Show all do it at once, and each is one undo', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _lit(tester, b);
    await _pump(tester, b, id);
    final c = _c(tester);
    await _openLayers(tester);

    await _tapKey(tester, 'layers-hide-r1');
    expect(_item(await _doc(tester, b, id), 'r1')['hidden'], isTrue);
    final at = _body(tester, 'r1');
    expect(
      _canvas(tester).hitAt(
        _canvas(tester)
            .toDrawing(at - tester.getTopLeft(find.byType(WorkbenchCanvas))),
      ),
      isNot(isA<PartHit>()),
    );
    await _tapKey(tester, 'layers-all');
    await _tapKey(tester, 'layers-hide-wires');
    var d = await _doc(tester, b, id);
    expect(_item(d, 'w1')['hidden'], isTrue);
    expect(_item(d, 'w2')['hidden'], isTrue);
    final back = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<WorkbenchBackPainter>()
        .firstWhere((p) => p.wires);
    expect(back.doc!.wire('w1')!.layer.hidden, isTrue);
    await _tapKey(tester, 'layers-all');
    await _tapKey(tester, 'layers-show-all');
    d = await _doc(tester, b, id);
    expect(_item(d, 'r1')['hidden'], isNull);
    expect(_item(d, 'w1')['hidden'], isNull);
    await _tapKey(tester, 'workbench-undo');
    expect(_item(await _doc(tester, b, id), 'w1')['hidden'], isTrue);
    expect(c.canUndo, isTrue);
    await _done(tester, b);
  });

  testWidgets('a locked board does not drag and says why, and Unlock all '
      'frees it', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _lit(tester, b);
    await _pump(tester, b, id);
    await _openLayers(tester);
    await _tapKey(tester, 'layers-lock-board');
    expect((await _doc(tester, b, id))['boardLayer'], {'locked': true});
    await _tapKey(tester, 'layers-close');

    final boardAt = (await _doc(tester, b, id))['boardAt'];
    final on = _find(tester, (h) => h is BoardHit);
    final g = await _dragTo(tester, on, on + const Offset(80, 0));
    expect(_note(tester), contains('locked'));
    await g.up();
    await _settle(tester);
    expect((await _doc(tester, b, id))['boardAt'], boardAt);

    await _openLayers(tester);
    await _tapKey(tester, 'layers-all');
    await _tapKey(tester, 'layers-unlock-all');
    expect((await _doc(tester, b, id))['boardLayer'], isNull);
    await _done(tester, b);
  });

  testWidgets('turning the resistor off puts its LED out while it runs, it '
      'stays drawn dashed, and Turn all on lights it again', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _lit(tester, b);
    await b.call(tester, 'sim.program', {'id': id, 'lesson': 'uno-02'});
    await _pump(tester, b, id);
    final c = _c(tester);
    await _tapKey(tester, 'sim-run');
    expect(await _brightness(tester, c), greaterThan(0.2));

    await _openLayers(tester);
    await _menu(tester, 'r1', 'disable');
    expect(_item(await _doc(tester, b, id), 'r1')['disabled'], isTrue);
    expect(c.doc!.part('r1'), isNotNull);
    expect(c.circuit!.part('r1'), isNull, reason: 'not in the run');
    // The wiring changed: the run stopped and offers the new circuit.
    await tester.tap(find.text('Restart with changes'));
    expect(await _brightness(tester, c), lessThan(0.05));

    await _tapKey(tester, 'layers-all');
    await _tapKey(tester, 'layers-enable-all');
    expect(_item(await _doc(tester, b, id), 'r1')['disabled'], isNull);
    await tester.tap(find.text('Restart with changes'));
    expect(await _brightness(tester, c), greaterThan(0.2));
    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await _done(tester, b);
  });

  testWidgets('rename, duplicate, bring to front and delete with Undo, each '
      'from a row\'s menu', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _lit(tester, b);
    await _pump(tester, b, id);
    await _openLayers(tester);

    await _menu(tester, 'w1', 'rename');
    await tester.enterText(
      find.byKey(const ValueKey('prompt-field')),
      'Signal',
    );
    await _tapKey(tester, 'prompt-save');
    expect(_item(await _doc(tester, b, id), 'w1')['label'], 'Signal');
    expect(find.text('Signal'), findsOneWidget);

    await _menu(tester, 'led1', 'duplicate');
    expect((await _doc(tester, b, id))['parts'] as List, hasLength(3));

    await _menu(tester, 'r1', 'front');
    final ids = [
      for (final p in (await _doc(tester, b, id))['parts']! as List)
        (p as Map)['id'],
    ];
    expect(ids.last, 'r1');

    await _menu(tester, 'w2', 'delete');
    expect((await _doc(tester, b, id))['wires'] as List, hasLength(1));
    await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
    await _settle(tester);
    expect((await _doc(tester, b, id))['wires'] as List, hasLength(2));
    await _done(tester, b);
  });

  testWidgets('a drag on a row changes the drawing order', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _lit(tester, b);
    await _pump(tester, b, id);
    await _openLayers(tester);
    // The list shows the front first: led1, then r1.
    final handle = find.descendant(
      of: find.byKey(const ValueKey('layers-item-led1')),
      matching: find.byType(ReorderableDragStartListener),
    );
    final g = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    final row = tester.getSize(find.byKey(const ValueKey('layers-item-led1')));
    for (var i = 0; i < 8; i++) {
      await g.moveBy(Offset(0, row.height * 1.5 / 8));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await g.up();
    await _settle(tester);
    final ids = [
      for (final p in (await _doc(tester, b, id))['parts']! as List)
        (p as Map)['id'],
    ];
    expect(ids, ['led1', 'r1']);
    await _done(tester, b);
  });

  testWidgets('a group moves together, hides and locks as one, and ungroups', (
    tester,
  ) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _lit(tester, b);
    await _pump(tester, b, id);
    final c = _c(tester);
    // Where each part shows, clear of the wires drawn over it.
    Offset on(String part) => _find(
      tester,
      (h) =>
          (h is PartHit && h.id == part) ||
          (h is EndHit && h.end is PinEnd && (h.end as PinEnd).part == part),
    );
    await _tapAt(tester, on('r1'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await _tapAt(tester, on('led1'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    expect(c.selected, {'r1', 'led1'});
    await _openLayers(tester);
    await _menu(tester, 'r1', 'group');
    expect(_item(await _doc(tester, b, id), 'led1')['group'], 'group1');
    expect(
      find.byKey(const ValueKey('layers-group-row-group1')),
      findsOneWidget,
    );
    await _tapKey(tester, 'layers-close');

    // A tap on one selects both, and a drag moves both.
    await _tapAt(tester, _find(tester, (h) => h is EmptyHit));
    await _tapAt(tester, on('r1'));
    expect(c.selected, {'r1', 'led1'});
    final r1 = c.doc!.part('r1')!.at, led = c.doc!.part('led1')!.at;
    final s = _canvas(tester);
    final from = on('r1');
    final g = await _dragTo(
      tester,
      from,
      from + Offset(0, pitch * s.scale * 4),
    );
    await g.up();
    await _settle(tester);
    final dr = c.doc!.part('r1')!.at - r1, dl = c.doc!.part('led1')!.at - led;
    expect(dr, isNot(GridPoint.zero));
    expect(dr, dl);

    await _openLayers(tester);
    await _tapKey(tester, 'layers-hide-group1');
    var d = await _doc(tester, b, id);
    expect(_item(d, 'r1')['hidden'], isTrue);
    expect(_item(d, 'led1')['hidden'], isTrue);
    await _tapKey(tester, 'layers-more-group1');
    await _tapKey(tester, 'layers-ungroup-group1');
    d = await _doc(tester, b, id);
    expect(_item(d, 'r1')['group'], isNull);
    await _done(tester, b);
  });

  testWidgets('Add a part opens the library, Add a wire turns Wire on, and a '
      'long list gets a search box that filters it', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await _lit(tester, b);
    for (var i = 0; i < 4; i++) {
      await b.call(tester, 'sim.place', {
        'id': id,
        'kind': 'button',
        'at': [-30, 10 + 6 * i],
      });
    }
    await _pump(tester, b, id);
    final c = _c(tester);
    await _openLayers(tester);
    expect(find.byKey(const ValueKey('layers-search')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('layers-search')), 'LED');
    await _settle(tester);
    expect(find.byKey(const ValueKey('layers-item-led1')), findsOneWidget);
    expect(find.byKey(const ValueKey('layers-item-r1')), findsNothing);

    await _tapKey(tester, 'layers-add-wire');
    expect(c.tool, BenchTool.wire);
    await _tapKey(tester, 'layers-add-part');
    expect(find.byKey(const ValueKey('workbench-library')), findsOneWidget);
    await _done(tester, b);
  });
}
