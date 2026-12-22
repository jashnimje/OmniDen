// Every change to the circuit is one the person meant, and they see it
// before it lands: the Move and Wire tools, wire ends moved by their
// handles, a lift on nothing putting the wire back, two fingers that never
// edit, the short warning, undo saying what it undid and the run rule.
// Each edit is read back from a real engine.
import 'dart:async';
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

Offset _hole(WidgetTester tester, String hole) =>
    _screen(tester, _c(tester).layout!.holeAt(hole)!);

Offset _pin(WidgetTester tester, String part, String pin) => _screen(
  tester,
  _c(tester).layout!.parts.firstWhere((p) => p.id == part).pins[pin]!,
);

Offset _body(WidgetTester tester, String part) => _screen(
  tester,
  _c(tester).layout!.parts.firstWhere((p) => p.id == part).body.center,
);

/// Where wire [id]'s end [i] (0 its start, 1 its end) is drawn.
Offset _wireEnd(WidgetTester tester, String id, int i) {
  final run = _c(tester).layout!.wires.firstWhere((w) => w.id == id);
  return _screen(tester, i == 0 ? run.points.first : run.points.last);
}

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

void main() {
  testWidgets('in Move a tap on a free hole or a pin never starts a wire, a '
      'drag on a part moves it and never wires; in Wire a drag pans and '
      'moves nothing', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'resistor',
      'part': 'r1',
      'hole': 'e10',
    });
    await _pump(tester, b, id);
    final c = _c(tester);
    expect(c.tool, BenchTool.move);

    await _tapAt(tester, _hole(tester, 'b20'));
    expect(c.draft, isNull);
    await _tapAt(tester, _pin(tester, 'r1', 'a'));
    expect(c.draft, isNull);
    expect(c.selected, {'r1'});

    // A drag on the part moves it and makes no wire.
    final at = c.doc!.part('r1')!.at;
    final s = _canvas(tester);
    final g = await _dragTo(
      tester,
      _body(tester, 'r1'),
      _body(tester, 'r1') + Offset(0, pitch * s.scale * 3),
    );
    await g.up();
    await _settle(tester);
    expect(c.doc!.part('r1')!.at, isNot(at));
    expect(c.doc!.wires, isEmpty);

    // In Wire, the same drag only pans.
    await _tapKey(tester, 'workbench-tool-wire');
    expect(c.selected, isEmpty);
    final now = c.doc!.part('r1')!.at;
    final offset = s.offset;
    final pan = await _dragTo(
      tester,
      _body(tester, 'r1'),
      _body(tester, 'r1') + const Offset(80, 0),
    );
    await pan.up();
    await _settle(tester);
    expect(s.offset - offset, const Offset(80, 0));
    expect(c.doc!.part('r1')!.at, now);
    expect(c.doc!.wires, isEmpty);
    expect(c.draft, isNull);
    await _done(tester, b);
  });

  testWidgets('a wire starts from the Wire tool or a pin\'s menu, the press '
      'shows what it joins before it lands, and Escape steps back', (
    tester,
  ) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'led',
      'part': 'led1',
      'hole': 'e10',
    });
    await _pump(tester, b, id);
    final c = _c(tester);

    // A pin's long-press menu starts a wire there and turns Wire on, and
    // the bench does not shift as it does.
    final offset = _canvas(tester).offset;
    final hold = await tester.startGesture(_pin(tester, 'led1', 'anode'));
    await tester.pump(const Duration(milliseconds: 600));
    await hold.up();
    await _settle(tester);
    await _tapKey(tester, 'workbench-menu-wire');
    expect(c.draft?.from, const PinEnd('led1', 'anode'));
    expect(c.tool, BenchTool.wire);
    expect(_canvas(tester).offset, offset);

    // A finger down on a target says what it joins before it lifts.
    final g = await tester.startGesture(_hole(tester, 'a20'));
    await tester.pump();
    expect(_note(tester), 'Nothing is joined there yet.');
    await g.up();
    await _settle(tester);
    expect((await b.wires(tester, id)).single.to, const HoleEnd('a20'));

    // Held past a long press in the Wire tool, a finger still starts a
    // wire when it lifts, and never arms a box.
    final held = await tester.startGesture(_hole(tester, 'a25'));
    await tester.pump(const Duration(milliseconds: 700));
    expect(_note(tester), 'Lift to start a wire at hole a25.');
    await held.up();
    await _settle(tester);
    expect(c.draft?.from, const HoleEnd('a25'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(c.draft, isNull);
    expect(c.tool, BenchTool.wire);
    expect(c.tool, BenchTool.wire, reason: 'the next wire starts at once');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(c.tool, BenchTool.move);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
    await _settle(tester);
    expect(c.tool, BenchTool.wire);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await _settle(tester);
    expect(c.tool, BenchTool.move);
    await _done(tester, b);
  });

  testWidgets('a wire end moves only from its handle once the wire is '
      'selected, lands on a free hole as one undo that says what it undid, '
      'and lifted on nothing goes back', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.call(tester, 'sim.wire', {
      'id': id,
      'from': 'board.D9',
      'to': 'a10',
    });
    await _pump(tester, b, id);
    final c = _c(tester);
    final s = _canvas(tester);

    // Not selected: a drag from its end pans and moves nothing.
    final offset = s.offset;
    var g = await _dragTo(
      tester,
      _wireEnd(tester, 'w1', 1),
      _hole(tester, 'a20'),
    );
    await g.up();
    await _settle(tester);
    expect(s.offset, isNot(offset));
    expect((await b.wires(tester, id)).single.to, const HoleEnd('a10'));

    // Selected, its end handle drags it, the target and what it joins in
    // view before the lift.
    await _tapAt(tester, _find(tester, (h) => h is WireHit && h.id == 'w1'));
    expect(c.selectedWire, 'w1');
    expect(_canvas(tester).handleAt(c.layout!.holeAt('a10')!), isNotNull);
    g = await _dragTo(tester, _wireEnd(tester, 'w1', 1), _hole(tester, 'c20'));
    expect(c.reshape?.to, const HoleEnd('c20'));
    expect(_note(tester), 'Nothing is joined there yet.');
    await g.up();
    await _settle(tester);
    var w = (await b.wires(tester, id)).single;
    expect(w.to, const HoleEnd('c20'));
    expect(w.from, const BoardEnd('D9'));
    expect(c.reshape, isNull);

    // Undo puts it back in one step and says what it undid.
    await _tapKey(tester, 'workbench-undo');
    expect((await b.wires(tester, id)).single.to, const HoleEnd('a10'));
    expect(
      find.text('Undid moving a wire end from hole a10 to hole c20.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(SnackBarAction, 'Redo'), findsOneWidget);

    // Lifted over nothing, the end goes back and nothing is recorded.
    await _tapAt(tester, _find(tester, (h) => h is WireHit && h.id == 'w1'));
    final undoBefore = c.canUndo;
    final empty = _find(tester, (h) => h is EmptyHit);
    g = await _dragTo(tester, _wireEnd(tester, 'w1', 1), empty);
    expect(_note(tester), 'Lift on a pin or a hole to move the end there.');
    await g.up();
    await _settle(tester);
    w = (await b.wires(tester, id)).single;
    expect(w.to, const HoleEnd('a10'));
    expect(c.canUndo, undoBefore);
    expect(c.reshape, isNull);
    await _done(tester, b);
  });

  testWidgets('a second finger mid-drag puts the wire end and the part back '
      'and only zooms', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.call(tester, 'sim.wire', {
      'id': id,
      'from': 'board.D9',
      'to': 'a10',
    });
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'resistor',
      'part': 'r1',
      'hole': 'e20',
    });
    await _pump(tester, b, id);
    final c = _c(tester);
    final s = _canvas(tester);

    await _tapAt(tester, _find(tester, (h) => h is WireHit && h.id == 'w1'));
    final g = await _dragTo(
      tester,
      _wireEnd(tester, 'w1', 1),
      _hole(tester, 'c14'),
    );
    expect(c.reshape, isNotNull);
    final scale = s.scale;
    final second = await tester.startGesture(
      _hole(tester, 'c14') + const Offset(120, 0),
    );
    await tester.pump();
    expect(c.reshape, isNull);
    await second.moveBy(const Offset(120, 0));
    await tester.pump();
    expect(s.scale, greaterThan(scale));
    await second.up();
    await g.up();
    await _settle(tester);
    expect((await b.wires(tester, id)).single.to, const HoleEnd('a10'));

    final at = c.doc!.part('r1')!.at;
    final p = await _dragTo(
      tester,
      _body(tester, 'r1'),
      _body(tester, 'r1') - const Offset(0, 90),
    );
    expect(c.dragging, {'r1'});
    final two = await tester.startGesture(
      tester.getCenter(find.byType(WorkbenchCanvas)) - const Offset(0, 200),
    );
    await tester.pump();
    expect(c.dragging, isNull);
    await two.up();
    await p.up();
    await _settle(tester);
    expect(c.doc!.part('r1')!.at, at);
    expect(c.canUndo, isFalse);
    await _done(tester, b);
  });

  testWidgets('a wire end headed for a short warns in red before it lands, '
      'and landing offers Undo', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.call(tester, 'sim.wire', {
      'id': id,
      'from': 'board.5V',
      'to': 'a5',
    });
    await b.call(tester, 'sim.wire', {
      'id': id,
      'from': 'board.GND',
      'to': 'a20',
    });
    await _pump(tester, b, id);
    final c = _c(tester);

    await _tapAt(tester, _find(tester, (h) => h is WireHit && h.id == 'w2'));
    final g = await _dragTo(
      tester,
      _wireEnd(tester, 'w2', 1),
      _hole(tester, 'c5'),
    );
    expect(_note(tester), startsWith('This joins 5V to GND, a short.'));
    final banner = tester.widget<OmniBanner>(
      find.descendant(
        of: find.byKey(const ValueKey('workbench-drag-note')),
        matching: find.byType(OmniBanner),
      ),
    );
    expect(banner.kind, BannerKind.error);
    final front = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<WorkbenchPainter>()
        .firstWhere((p) => p.marks);
    expect(front.targetShort, isTrue);
    expect(front.target, c.layout!.holeAt('c5'));
    await g.up();
    await _settle(tester);
    expect((await b.wires(tester, id))[1].to, const HoleEnd('c5'));
    expect(find.textContaining('That makes a short.'), findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
    await _settle(tester);
    expect((await b.wires(tester, id))[1].to, const HoleEnd('a20'));
    await _done(tester, b);
  });

  testWidgets('a drag along a selected wire moves the whole wire by whole '
      'holes, and the menu adds a bend and takes the bends out', (
    tester,
  ) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.call(tester, 'sim.wire', {'id': id, 'from': 'a10', 'to': 'a14'});
    await _pump(tester, b, id);
    final c = _c(tester);
    final s = _canvas(tester);

    await _tapAt(tester, _find(tester, (h) => h is WireHit && h.id == 'w1'));
    // Once selected, the ends are handles: the drag starts along the wire.
    final onWire = _find(tester, (h) => h is WireHit && h.id == 'w1');
    final g = await _dragTo(
      tester,
      onWire,
      onWire + Offset(0, pitch * s.scale * 3),
    );
    await g.up();
    await _settle(tester);
    final w = (await b.wires(tester, id)).single;
    expect([w.from, w.to], const [HoleEnd('a13'), HoleEnd('a17')]);

    final hold = await tester.startGesture(
      _find(tester, (h) => h is WireHit && h.id == 'w1'),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await hold.up();
    await _settle(tester);
    await _tapKey(tester, 'workbench-menu-bend');
    expect((await b.wires(tester, id)).single.bends, hasLength(1));
    expect(c.selectedWire, 'w1');
    final again = await tester.startGesture(
      _find(tester, (h) => h is WireHit && h.id == 'w1'),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await again.up();
    await _settle(tester);
    await _tapKey(tester, 'workbench-menu-straighten');
    expect((await b.wires(tester, id)).single.bends, isEmpty);
    await _done(tester, b);
  });

  testWidgets('a tap on a wire right where it runs past a part selects the '
      'wire, not the part', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'resistor',
      'part': 'r1',
      'hole': 'c10',
    });
    // A wire straight across the resistor's body.
    await b.call(tester, 'sim.wire', {'id': id, 'from': 'a12', 'to': 'e12'});
    await _pump(tester, b, id);
    final c = _c(tester);
    final l = c.layout!;
    final body = l.parts.single.body;
    final run = l.wires.single;
    final over = Offset(body.center.dx, run.points.first.dy);
    expect(body.contains(over), isTrue, reason: 'the wire crosses the body');
    await _tapAt(tester, _screen(tester, over));
    expect(c.selectedWire, 'w1');
    expect(c.selected, isEmpty);
    await _done(tester, b);
  });

  testWidgets('a value changed while it runs goes on live, and a wiring '
      'change stops the run with Restart with changes', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.call(tester, 'sim.place', {
      'id': id,
      'kind': 'resistor',
      'part': 'r1',
      'hole': 'e10',
    });
    await b.call(tester, 'sim.program', {
      'id': id,
      'hex': File('assets/samples/blink/uno.hex').readAsStringSync(),
    });
    await _pump(tester, b, id);
    final c = _c(tester);
    await _tapKey(tester, 'sim-run');
    final run = c.sim!;
    expect(run.wantsRun, isTrue);

    unawaited(c.setProp('r1', 'ohms', 470));
    await _settle(tester);
    expect(c.doc!.part('r1')!.props['ohms'], 470);
    expect(c.sim, same(run));
    expect(run.wantsRun, isTrue);
    expect(c.runStale, isFalse);

    await _tapKey(tester, 'workbench-tool-wire');
    await _tapAt(tester, _pin(tester, 'r1', 'a'));
    final pad = c.layout!.header.firstWhere((p) => p.pin.label == 'pin 9');
    await _tapAt(tester, _screen(tester, pad.at));
    expect((await b.wires(tester, id)), hasLength(1));
    expect(c.sim, isNot(same(run)));
    expect(c.sim!.wantsRun, isFalse);
    expect(
      find.byKey(const ValueKey('workbench-restart-banner')),
      findsOneWidget,
    );
    await tester.tap(find.text('Restart with changes'));
    await _settle(tester);
    expect(c.sim!.wantsRun, isTrue);
    expect(
      find.byKey(const ValueKey('workbench-restart-banner')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await _done(tester, b);
  });
}
