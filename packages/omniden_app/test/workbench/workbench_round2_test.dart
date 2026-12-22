// The workbench driven as a user drives it, on a real engine: keys, the
// part and wire menus, the selection bar, the bar on a phone, wiring from a
// list, the part properties, the tools and the program, and every gesture
// on the bench. Each edit is read back from the engine with `sim.show`.
import 'dart:io';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/simulator/breadboard_layout.dart';
import 'package:omniden_app/ui/simulator/logic_view.dart';
import 'package:omniden_app/ui/simulator/sim_controller.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/theme.dart';
import 'package:omniden_app/ui/tools/plotter.dart';
import 'package:omniden_app/ui/workbench/workbench_canvas.dart';
import 'package:omniden_app/ui/workbench/workbench_controller.dart';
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

  Future<void> open(WidgetTester tester) => tester.runAsync(() async {
    home = await Directory.systemTemp.createTemp('omni_bench2');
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

  /// The circuit as the engine keeps it now.
  Future<Map<String, Object?>> doc(WidgetTester tester, String id) async {
    final r = await call(tester, 'sim.show', {'id': id});
    return ((r['circuit']! as Map)['doc']! as Map).cast<String, Object?>();
  }

  Future<String> circuit(
    WidgetTester tester, {
    Map<String, Object?> args = const {'name': 'Test', 'board': 'uno'},
  }) async {
    final r = await call(tester, 'sim.new', args);
    return '${(r['circuit']! as Map)['id']}';
  }

  Future<void> place(
    WidgetTester tester,
    String id,
    String kind,
    String part, {
    String? hole,
    List<int>? at,
  }) => call(tester, 'sim.place', {
    'id': id,
    'kind': kind,
    'part': part,
    'hole': ?hole,
    'at': ?at,
  });

  Future<void> close(WidgetTester tester) => tester.runAsync(() async {
    await engine.close();
    await home.delete(recursive: true);
  });
}

List<Map<String, Object?>> _parts(Map<String, Object?> doc) => [
  for (final p in doc['parts']! as List) (p as Map).cast<String, Object?>(),
];

List<Map<String, Object?>> _wires(Map<String, Object?> doc) => [
  for (final w in doc['wires']! as List) (w as Map).cast<String, Object?>(),
];

Map<String, Object?>? _part(Map<String, Object?> doc, String id) =>
    _parts(doc).where((p) => p['id'] == id).firstOrNull;

Future<void> _pump(
  WidgetTester tester,
  _Bench b,
  Widget home, {
  Size size = const Size(1280, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // A page open before is closed, so this one opens afresh.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        engineConnectionProvider.overrideWithValue(b.client),
        workbenchSimHostProvider.overrideWithValue(LocalSimHost.new),
      ],
      child: MaterialApp(
        theme: omniTheme(),
        scaffoldMessengerKey: messengerKey,
        home: home,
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

/// Waits for the engine until [ok] holds.
Future<void> _until(WidgetTester tester, bool Function() ok) async {
  for (var i = 0; i < 40 && !ok(); i++) {
    await _settle(tester, rounds: 5);
  }
  expect(ok(), isTrue);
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

Offset _pin(WidgetTester tester, String part, String pin) => _screen(
  tester,
  _c(tester).layout!.parts.firstWhere((p) => p.id == part).pins[pin]!,
);

Offset _hole(WidgetTester tester, String hole) =>
    _screen(tester, _c(tester).layout!.holeAt(hole)!);

/// The first point on the bench, on screen, where [ok] holds of what is
/// under it.
Offset _find(WidgetTester tester, bool Function(CanvasHit hit, Offset at) ok) {
  final s = _canvas(tester);
  final r = tester.getRect(find.byType(WorkbenchCanvas));
  for (var y = 12.0; y < r.height - 12; y += 9) {
    for (var x = 12.0; x < r.width - 12; x += 9) {
      final at = s.toDrawing(Offset(x, y));
      if (ok(s.hitAt(at), at)) return r.topLeft + Offset(x, y);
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

Future<void> _key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool ctrl = false,
  bool shift = false,
}) async {
  if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
  await _settle(tester);
}

/// Holds a finger at [at] past the long press, then lifts it.
Future<void> _longPressAt(WidgetTester tester, Offset at) async {
  final g = await tester.startGesture(at);
  await tester.pump(const Duration(milliseconds: 600));
  await g.up();
  await _settle(tester);
}

WorkbenchPainter _front(WidgetTester tester) => tester
    .widgetList<CustomPaint>(
      find.descendant(
        of: find.byType(WorkbenchCanvas),
        matching: find.byType(CustomPaint),
      ),
    )
    .map((w) => w.painter)
    .whereType<WorkbenchPainter>()
    .firstWhere((p) => p.marks);

void main() {
  testWidgets('keys rotate, flip, nudge, duplicate and delete the selection, '
      'undo and redo it, zoom the bench and Escape lets go', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.place(tester, id, 'resistor', 'r1', hole: 'e10');
    await _pump(tester, b, WorkbenchPage(id: id));
    final c = _c(tester);
    await _tapAt(tester, _body(tester, 'r1'));
    expect(c.selected, {'r1'});

    final start = _part(await b.doc(tester, id), 'r1')!;
    final rot = (start['rot'] as int?) ?? 0;
    await _key(tester, LogicalKeyboardKey.keyR);
    expect(_part(await b.doc(tester, id), 'r1')!['rot'] ?? 0, (rot + 90) % 360);
    await _key(tester, LogicalKeyboardKey.keyF);
    expect(_part(await b.doc(tester, id), 'r1')!['flip'], isTrue);

    List<int> at() => [...c.doc!.part('r1')!.at.toJson()];
    final before = at();
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(_part(await b.doc(tester, id), 'r1')!['at'], [
      before[0] + 1,
      before[1],
    ]);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(at(), [before[0] + 1, before[1] + 1]);
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    expect(_part(await b.doc(tester, id), 'r1')!['at'], before);

    // D duplicates and selects the copy; Delete takes the copy away.
    await _key(tester, LogicalKeyboardKey.keyD);
    expect(_parts(await b.doc(tester, id)).map((p) => p['id']), ['r1', 'r2']);
    expect(c.selected, {'r2'});
    await _key(tester, LogicalKeyboardKey.delete);
    expect(_parts(await b.doc(tester, id)).map((p) => p['id']), ['r1']);

    // Ctrl+Z puts it back, Ctrl+Shift+Z and Ctrl+Y take it away again.
    await _key(tester, LogicalKeyboardKey.keyZ, ctrl: true);
    expect(_parts(await b.doc(tester, id)), hasLength(2));
    await _key(tester, LogicalKeyboardKey.keyZ, ctrl: true, shift: true);
    expect(_parts(await b.doc(tester, id)), hasLength(1));
    await _key(tester, LogicalKeyboardKey.keyZ, ctrl: true);
    expect(_parts(await b.doc(tester, id)), hasLength(2));
    await _key(tester, LogicalKeyboardKey.keyY, ctrl: true);
    expect(_parts(await b.doc(tester, id)), hasLength(1));

    // Plus and minus zoom about the middle of the view.
    final s = _canvas(tester);
    final scale = s.scale;
    await _key(tester, LogicalKeyboardKey.equal);
    expect(s.scale, closeTo(scale * 1.25, 1e-9));
    await _key(tester, LogicalKeyboardKey.minus);
    expect(s.scale, closeTo(scale, 1e-9));
    await _key(tester, LogicalKeyboardKey.numpadAdd);
    expect(s.scale, closeTo(scale * 1.25, 1e-9));
    await _key(tester, LogicalKeyboardKey.numpadSubtract);
    expect(s.scale, closeTo(scale, 1e-9));

    // A key the bench has no use for is left alone.
    await _key(tester, LogicalKeyboardKey.keyQ);
    expect(_parts(await b.doc(tester, id)), hasLength(1));

    await _tapAt(tester, _body(tester, 'r1'));
    expect(c.selected, {'r1'});
    await _key(tester, LogicalKeyboardKey.escape);
    expect(c.selected, isEmpty);
    await _done(tester, b);
  });

  testWidgets('a long press on a part opens its menu, and every choice in it '
      'edits the part; a long press on a pin opens its part\'s menu', (
    tester,
  ) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.place(tester, id, 'resistor', 'r1', hole: 'e10');
    await b.place(tester, id, 'servo', 's1', at: [0, 40]);
    await _pump(tester, b, WorkbenchPage(id: id));
    final c = _c(tester);

    Future<void> menu(String part, String choice) async {
      await _longPressAt(tester, _body(tester, part));
      expect(
        find.byKey(const ValueKey('workbench-menu-rotate')),
        findsOneWidget,
      );
      await _tapKey(tester, 'workbench-menu-$choice');
    }

    final rot = (_part(await b.doc(tester, id), 'r1')!['rot'] as int?) ?? 0;
    await menu('r1', 'rotate');
    expect(c.selected, {'r1'});
    expect(_part(await b.doc(tester, id), 'r1')!['rot'] ?? 0, (rot + 90) % 360);
    await menu('r1', 'flip');
    expect(_part(await b.doc(tester, id), 'r1')!['flip'], isTrue);
    await menu('r1', 'duplicate');
    expect(_part(await b.doc(tester, id), 'r2'), isNotNull);
    expect(c.selected, {'r2'});

    // Copy keeps a clip, and Paste on the More menu drops it.
    expect(find.byKey(const ValueKey('workbench-more-paste')), findsNothing);
    await menu('r1', 'copy');
    expect(c.clip, isNotNull);
    await _tapKey(tester, 'workbench-more');
    await _tapKey(tester, 'workbench-more-paste');
    expect(_parts(await b.doc(tester, id)), hasLength(4));

    await menu('r1', 'props');
    expect(find.byKey(const ValueKey('workbench-props')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('workbench-props')),
        matching: find.text('Resistor 1'),
      ),
      findsWidgets,
    );
    await tester.tapAt(const Offset(10, 10));
    await _settle(tester);
    expect(find.byKey(const ValueKey('workbench-props')), findsNothing);

    await menu('r1', 'delete');
    expect(_part(await b.doc(tester, id), 'r1'), isNull);

    // The servo stands off the board; a long press on its signal pin
    // selects it and offers its menu, and Delete takes it.
    await _longPressAt(tester, _pin(tester, 's1', 'signal'));
    expect(c.selected, {'s1'});
    await _tapKey(tester, 'workbench-menu-delete');
    expect(_part(await b.doc(tester, id), 's1'), isNull);
    await _done(tester, b);
  });

  testWidgets('a right click opens the same menu at the mouse', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.place(tester, id, 'led', 'led1', hole: 'e10');
    await _pump(tester, b, WorkbenchPage(id: id));
    final mouse = await tester.startGesture(
      _body(tester, 'led1'),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await mouse.up();
    await _settle(tester);
    expect(_c(tester).selected, {'led1'});
    await _tapKey(tester, 'workbench-menu-flip');
    expect(_part(await b.doc(tester, id), 'led1')!['flip'], isTrue);
    await mouse.removePointer();
    await _done(tester, b);
  });

  testWidgets('a wire drawn on the bench is selected by a tap, coloured from '
      'the bar and its menu, deleted, and an undo and redo of it let go of '
      'the selection', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.place(tester, id, 'servo', 's1', at: [0, 40]);
    await _pump(tester, b, WorkbenchPage(id: id));
    final c = _c(tester);

    // A wire from the servo's signal pin out to the side and to a hole.
    await _tapKey(tester, 'workbench-tool-wire');
    await _tapAt(tester, _pin(tester, 's1', 'signal'));
    await _tapAt(
      tester,
      _screen(tester, c.layout!.px(const GridPoint(-8, 30))),
    );
    await _tapAt(tester, _hole(tester, 'a20'));
    final wire = _wires(await b.doc(tester, id)).single;
    expect(wire['from'], 's1.signal');
    expect(wire['to'], 'a20');
    final wireId = '${wire['id']}';
    await _tapKey(tester, 'workbench-tool-move');

    final onWire = _find(tester, (hit, _) => hit is WireHit);
    // A finger on the wire lights the holes it joins.
    final touch = await tester.startGesture(onWire);
    await tester.pump();
    final back = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<WorkbenchBackPainter>()
        .firstWhere((p) => p.board);
    expect(back.litHoles, contains('a20'));
    await touch.up();
    await _settle(tester);
    expect(c.selectedWire, wireId);
    expect(find.byKey(const ValueKey('workbench-colours')), findsOneWidget);
    await _tapKey(tester, 'workbench-colour-blue');
    expect(_wires(await b.doc(tester, id)).single['color'], 'blue');

    await _longPressAt(tester, onWire);
    await _tapKey(tester, 'workbench-menu-colour-green');
    expect(_wires(await b.doc(tester, id)).single['color'], 'green');
    await _longPressAt(tester, onWire);
    await _tapKey(tester, 'workbench-menu-delete');
    expect(_wires(await b.doc(tester, id)), isEmpty);

    await _key(tester, LogicalKeyboardKey.keyZ, ctrl: true);
    expect(_wires(await b.doc(tester, id)), hasLength(1));
    await _tapAt(tester, onWire);
    expect(c.selectedWire, wireId);
    await _tapKey(tester, 'workbench-bar-delete');
    expect(_wires(await b.doc(tester, id)), isEmpty);
    await _key(tester, LogicalKeyboardKey.keyZ, ctrl: true);
    await _tapAt(tester, onWire);
    expect(c.selectedWire, wireId);
    // The wire selected goes with a redo of its delete.
    await _key(tester, LogicalKeyboardKey.keyY, ctrl: true);
    expect(_wires(await b.doc(tester, id)), isEmpty);
    expect(c.selectedWire, isNull);
    expect(find.byKey(const ValueKey('workbench-colours')), findsNothing);
    await _done(tester, b);
  });

  testWidgets('on a phone Flip and Duplicate wait under the bar\'s More, and '
      'the parts open under the bench', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.place(tester, id, 'resistor', 'r1', hole: 'e10');
    await _pump(tester, b, WorkbenchPage(id: id), size: const Size(412, 915));
    await _tapAt(tester, _body(tester, 'r1'));
    expect(find.byKey(const ValueKey('workbench-bar-flip')), findsNothing);
    await _tapKey(tester, 'workbench-bar-more');
    await _tapKey(tester, 'workbench-bar-flip');
    expect(_part(await b.doc(tester, id), 'r1')!['flip'], isTrue);
    await _tapKey(tester, 'workbench-bar-more');
    await _tapKey(tester, 'workbench-bar-duplicate');
    expect(_parts(await b.doc(tester, id)), hasLength(2));

    await _tapKey(tester, 'workbench-bar-add');
    final library = tester.getRect(
      find.byKey(const ValueKey('workbench-library')),
    );
    final bench = tester.getRect(find.byType(WorkbenchCanvas));
    expect(library.top, greaterThanOrEqualTo(bench.bottom - 1));
    await _done(tester, b);
  });

  testWidgets('a part dragged out of the library lands where it is dropped, '
      'and a search that finds nothing says so', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await _pump(tester, b, WorkbenchPage(id: id));
    await _tapKey(tester, 'workbench-add');
    expect(find.byKey(const ValueKey('workbench-add-hint')), findsOneWidget);

    final drop = _find(
      tester,
      (hit, at) => hit is EmptyHit && _c(tester).layout!.holeAt('a1') != null,
    );
    // The library holds more parts than its panel shows at once.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('workbench-part-buzzer')),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('workbench-library')),
            matching: find.byType(Scrollable),
          )
          // The list's, after the search field's own.
          .last,
    );
    await tester.pump();
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('workbench-part-buzzer'))),
    );
    await tester.pump(const Duration(milliseconds: 400));
    for (var i = 1; i <= 8; i++) {
      await g.moveTo(
        Offset.lerp(
          tester.getCenter(find.byKey(const ValueKey('workbench-part-buzzer'))),
          drop,
          i / 8,
        )!,
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await _settle(tester);
    final c = _c(tester);
    await _until(tester, () => c.doc!.parts.isNotEmpty);
    expect(_parts(await b.doc(tester, id)).single['kind'], 'buzzer');
    expect(c.selected, {c.doc!.parts.single.id});

    await tester.enterText(
      find.byKey(const ValueKey('workbench-library-search')),
      'flux capacitor',
    );
    await _settle(tester, rounds: 2);
    expect(find.text('No part matches "flux capacitor".'), findsOneWidget);
    await _done(tester, b);
  });

  testWidgets('Wire from a list joins the pin picked to the pin picked next '
      'and says so', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.place(tester, id, 'led', 'led1', hole: 'e10');
    await _pump(tester, b, WorkbenchPage(id: id));

    // Closing the first list leaves the bench as it was.
    await _tapKey(tester, 'workbench-more');
    await _tapKey(tester, 'workbench-more-wire-list');
    expect(find.byKey(const ValueKey('workbench-a11y-from')), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await _settle(tester);
    expect(_wires(await b.doc(tester, id)), isEmpty);

    await _tapKey(tester, 'workbench-more');
    await _tapKey(tester, 'workbench-more-wire-list');
    // Holes are not where a wire starts from the list.
    expect(find.byKey(const ValueKey('workbench-a11y-a1')), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('workbench-a11y-search')),
      'D9',
    );
    await _settle(tester, rounds: 2);
    await _tapKey(tester, 'workbench-a11y-board.D9');
    expect(find.byKey(const ValueKey('workbench-a11y-to')), findsOneWidget);
    expect(find.text('Wire board pin D9 to'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('workbench-a11y-search')),
      'anode',
    );
    await _settle(tester, rounds: 2);
    await _tapKey(tester, 'workbench-a11y-led1.anode');
    final w = _wires(await b.doc(tester, id)).single;
    expect((w['from'], w['to']), ('board.D9', 'led1.anode'));
    expect(find.byKey(const ValueKey('workbench-wired')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('workbench-wired'))).data,
      startsWith('Wired '),
    );
    await _done(tester, b);
  });

  testWidgets('properties: the label, a colour, a switch, a value typed '
      'wrong or out of range, the slider, and a value left without Enter', (
    tester,
  ) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.place(tester, id, 'led', 'led1', hole: 'e10');
    await b.place(tester, id, 'dht22', 't1', at: [-12, 40]);
    await _pump(tester, b, WorkbenchPage(id: id));
    await _tapAt(tester, _body(tester, 'led1'));
    await _tapKey(tester, 'workbench-bar-props');
    expect(find.byKey(const ValueKey('workbench-props')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('workbench-prop-label')),
      'Status',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    expect(_part(await b.doc(tester, id), 'led1')!['label'], 'Status');

    await _tapKey(tester, 'workbench-prop-color-green');
    expect(
      (_part(await b.doc(tester, id), 'led1')!['props']! as Map)['color'],
      'green',
    );

    Object? maxMa(Map<String, Object?> doc) =>
        ((_part(doc, 'led1')!['props'] as Map?) ?? const {})['max_ma'];
    final field = find.byKey(const ValueKey('workbench-prop-max_ma-text'));
    await tester.enterText(field, 'lots');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    expect(find.text('Type a value such as 4k7, 220 or 100n.'), findsOneWidget);
    await tester.enterText(field, '5k');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    expect(find.text('Max ma is at most 1000.'), findsOneWidget);
    expect(maxMa(await b.doc(tester, id)), isNot(5000));
    await tester.enterText(field, '30');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    expect(maxMa(await b.doc(tester, id)), 30);
    expect(find.text('Max ma is at most 1000.'), findsNothing);

    // The slider sets the value where it is let go.
    final slider = find.byKey(const ValueKey('workbench-prop-max_ma-slider'));
    await tester.ensureVisible(slider);
    await tester.drag(slider, const Offset(120, 0));
    await _settle(tester);
    final slid = maxMa(await b.doc(tester, id))! as num;
    expect(slid, greaterThan(30));
    expect(slid, lessThanOrEqualTo(1000));

    // Typed and not entered, the value is kept as the sheet closes.
    await tester.enterText(field, '25');
    await _settle(tester, rounds: 2);
    await tester.tapAt(const Offset(10, 10));
    await _settle(tester);
    expect(find.byKey(const ValueKey('workbench-props')), findsNothing);
    expect(maxMa(await b.doc(tester, id)), 25);

    // A sensor's switch.
    await _tapAt(tester, _body(tester, 't1'));
    await _tapKey(tester, 'workbench-bar-props');
    final pullup = find.byKey(const ValueKey('workbench-prop-pullup'));
    expect(tester.widget<SwitchListTile>(pullup).value, isTrue);
    await _tapKey(tester, 'workbench-prop-pullup');
    expect(
      (_part(await b.doc(tester, id), 't1')!['props']! as Map)['pullup'],
      isFalse,
    );
    expect(tester.widget<SwitchListTile>(pullup).value, isFalse);
    await _done(tester, b);
  });

  testWidgets('the tools: the program from a lesson, the serial monitor, '
      'plotter and logic view, and the meter reading a part from a tap', (
    tester,
  ) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.place(tester, id, 'servo', 's1', at: [0, 40]);
    await _pump(tester, b, WorkbenchPage(id: id));
    final c = _c(tester);
    await _tapKey(tester, 'workbench-tools');
    expect(find.byKey(const ValueKey('workbench-tools-panel')), findsOneWidget);

    await _tapKey(tester, 'workbench-tools-program');
    final sheet = find.byKey(const ValueKey('workbench-program-sheet'));
    expect(sheet, findsOneWidget);
    final lesson = find.byKey(
      const ValueKey('workbench-program-lesson-uno-02'),
    );
    for (var i = 0; i < 40 && lesson.evaluate().isEmpty; i++) {
      await _settle(tester, rounds: 2);
    }
    await tester.scrollUntilVisible(
      lesson,
      200,
      scrollable: find
          .descendant(of: sheet, matching: find.byType(Scrollable))
          .first,
    );
    final title = tester.widget<OmniListRow>(lesson).title;
    await tester.tap(lesson);
    await _until(tester, () => c.program.hex != null);
    await _settle(tester);
    expect(sheet, findsNothing);
    expect(c.program.label, 'Lesson: $title');
    final shown = await b.call(tester, 'sim.show', {'id': id});
    expect(
      ((shown['circuit']! as Map)['program']! as Map)['label'],
      'Lesson: $title',
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('workbench-tools-program')),
        matching: find.text('Lesson: $title'),
      ),
      findsOneWidget,
    );

    await _tapKey(tester, 'workbench-tool-plotter');
    expect(find.byType(Plotter), findsOneWidget);
    await _tapKey(tester, 'workbench-tool-logic');
    expect(find.byType(LogicView), findsOneWidget);

    // With the meter on, a tap on a part where no net is reads the part.
    await _tapKey(tester, 'workbench-tool-meter');
    final onBody = _find(
      tester,
      (hit, at) =>
          hit is PartHit &&
          hit.id == 's1' &&
          c.layout!.netAt(at, reach: _canvas(tester).reach) == null,
    );
    await _tapAt(tester, onBody);
    expect(c.sim!.probe, const PartProbe('s1'));
    expect(c.selected, isEmpty);
    expect(
      tester
          .widget<OmniFilterChip>(
            find.byKey(const ValueKey('workbench-meter-s1')),
          )
          .selected,
      isTrue,
    );
    // Another tool turns the meter off.
    await _tapKey(tester, 'workbench-tool-serial');
    expect(c.sim!.probe, isNull);
    await _done(tester, b);
  });

  testWidgets('the wiring warning closes, and its Show opens the tools with '
      'the wiring notes; a run\'s problems close and stay closed', (
    tester,
  ) async {
    final b = _Bench();
    await b.open(tester);
    final full = await b.circuit(
      tester,
      args: const {'name': 'Full', 'board': 'uno', 'breadboard': 'full'},
    );
    for (final w in [
      {'from': 'board.5V', 'to': 'w5', 'color': 'red'},
      {'from': 'w40', 'to': 'a40', 'color': 'red'},
    ]) {
      await b.call(tester, 'sim.wire', {'id': full, ...w});
    }
    await b.place(tester, full, 'led', 'led1', hole: 'e40');
    await _pump(tester, b, WorkbenchPage(id: full));
    final warning = find.byKey(const ValueKey('workbench-wiring-warning'));
    expect(warning, findsOneWidget);
    await tester.tap(
      find.descendant(of: warning, matching: find.byIcon(OmniIcons.close)),
    );
    await _settle(tester);
    expect(warning, findsNothing);

    await _pump(tester, b, WorkbenchPage(id: full));
    await tester.tap(find.descendant(of: warning, matching: find.text('Show')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('workbench-tools-panel')), findsOneWidget);
    final notes = find.byKey(const ValueKey('workbench-notes'));
    expect(notes, findsOneWidget);
    expect(
      find.descendant(of: notes, matching: find.byType(OmniListRow)),
      findsWidgets,
    );

    // An LED with no resistor: its problem shows, and closed it stays away.
    final id = await b.circuit(tester);
    await b.place(tester, id, 'led', 'led1', hole: 'e10');
    for (final w in [
      {'from': 'board.D2', 'to': 'a10'},
      {'from': 'a11', 'to': 'board.GND'},
    ]) {
      await b.call(tester, 'sim.wire', {'id': id, ...w});
    }
    await b.call(tester, 'sim.program', {
      'id': id,
      'hex': File('assets/samples/blink/uno.hex').readAsStringSync(),
    });
    await _pump(tester, b, WorkbenchPage(id: id));
    await _tapKey(tester, 'sim-run');
    final strip = find.byKey(const ValueKey('workbench-problems'));
    for (var i = 0; i < 40 && strip.evaluate().isEmpty; i++) {
      await _settle(tester, rounds: 3);
    }
    expect(strip, findsOneWidget);
    await tester.tap(
      find.descendant(of: strip, matching: find.byIcon(OmniIcons.close)),
    );
    await _settle(tester, rounds: 40);
    expect(strip, findsNothing);
    expect(_c(tester).sim!.problems, isNotEmpty);
    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await _done(tester, b);
  });

  testWidgets('a wire on the way when the run changes wiring: the run stops '
      'and Restart with changes runs the new circuit, and an undo of the part '
      'a wire is drawn from drops the wire', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.call(tester, 'sim.program', {
      'id': id,
      'hex': File('assets/samples/blink/uno.hex').readAsStringSync(),
    });
    await _pump(tester, b, WorkbenchPage(id: id));
    final c = _c(tester);
    await _tapKey(tester, 'workbench-add');
    await _tapKey(tester, 'workbench-part-led');
    await _until(tester, () => c.doc!.parts.isNotEmpty);
    await _tapKey(tester, 'workbench-library-close');
    await _key(tester, LogicalKeyboardKey.escape);
    await _tapKey(tester, 'sim-run');
    final first = c.sim!;
    expect(first.wantsRun, isTrue);

    // A wire from the LED's anode changes what is joined: the run stops,
    // and the bench offers the new circuit.
    await _tapKey(tester, 'workbench-tool-wire');
    await _tapAt(tester, _pin(tester, 'led1', 'anode'));
    expect(c.draft?.from, const PinEnd('led1', 'anode'));
    final pad = c.layout!.header.firstWhere((p) => p.pin.label == 'pin 9');
    await _tapAt(tester, _screen(tester, pad.at));
    await _until(tester, () => c.doc!.wires.isNotEmpty);
    expect(_wires(await b.doc(tester, id)).single['to'], 'board.D9');
    expect(c.sim, isNot(same(first)));
    expect(c.sim!.wantsRun, isFalse);
    expect(c.runStale, isTrue);
    final banner = find.byKey(const ValueKey('workbench-restart-banner'));
    expect(banner, findsOneWidget);
    await tester.tap(
      find.descendant(of: banner, matching: find.text('Restart with changes')),
    );
    await _settle(tester);
    expect(c.sim!.wantsRun, isTrue);
    expect(c.runStale, isFalse);
    expect(banner, findsNothing);
    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await _settle(tester);

    // Undo the wire, then the LED, with a wire from it being drawn.
    await _key(tester, LogicalKeyboardKey.keyZ, ctrl: true);
    expect(_wires(await b.doc(tester, id)), isEmpty);
    await _tapAt(tester, _pin(tester, 'led1', 'anode'));
    expect(c.draft, isNotNull);
    await tester.tap(find.byKey(const ValueKey('workbench-undo')));
    await _settle(tester);
    expect(_parts(await b.doc(tester, id)), isEmpty);
    expect(c.draft, isNull);
    await _done(tester, b);
  });

  testWidgets('a button held on the bench while it runs is pressed, and let '
      'go when the finger lifts', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.place(tester, id, 'button', 'btn1', hole: 'e10');
    await b.call(tester, 'sim.program', {
      'id': id,
      'hex': File('assets/samples/blink/uno.hex').readAsStringSync(),
    });
    await _pump(tester, b, WorkbenchPage(id: id));
    final c = _c(tester);
    await _tapKey(tester, 'sim-run');
    await _until(tester, () => c.sim!.parts['btn1'] != null);
    final g = await tester.startGesture(_body(tester, 'btn1'));
    await tester.pump();
    expect(c.sim!.parts['btn1']!['pressed'], isTrue);
    // Held, it is never selected or dragged.
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byKey(const ValueKey('workbench-menu-rotate')), findsNothing);
    await g.up();
    await tester.pump();
    expect(c.sim!.parts['btn1']!['pressed'], isFalse);
    expect(c.selected, isEmpty);
    await tester.tap(find.byKey(const ValueKey('sim-run')));
    await _done(tester, b);
  });

  testWidgets('gestures on the bench: taps select the board, add with Shift '
      'and let go on empty space; a drag pans, moves the board or a part by '
      'its pin; a cancelled drag leaves it; a held press on space that is '
      'let go selects nothing', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.place(tester, id, 'resistor', 'r1', hole: 'e10');
    await b.place(tester, id, 'led', 'led1', hole: 'e20');
    await b.place(tester, id, 'servo', 's1', at: [0, 40]);
    await _pump(tester, b, WorkbenchPage(id: id));
    final c = _c(tester);
    final s = _canvas(tester);

    final onBoard = _find(tester, (hit, _) => hit is BoardHit);
    await _tapAt(tester, onBoard);
    expect(c.selected, {'board'});
    expect(find.byKey(const ValueKey('workbench-selection')), findsNothing);

    await _tapAt(tester, _body(tester, 'r1'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await _tapAt(tester, _body(tester, 'led1'));
    expect(c.selected, {'r1', 'led1'});
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('workbench-selection')))
          .data,
      '2 parts',
    );
    await _tapAt(tester, _body(tester, 'r1'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    expect(c.selected, {'led1'});

    final empty = _find(tester, (hit, _) => hit is EmptyHit);
    await _tapAt(tester, empty);
    expect(c.selected, isEmpty);

    // A held press on empty space arms a box; let go there, it selects
    // nothing.
    await _longPressAt(tester, empty);
    expect(c.selected, isEmpty);
    expect(_front(tester).box, isNull);

    // A drag on empty space pans the view by as far as the finger went.
    final offset = s.offset;
    await tester.dragFrom(empty, const Offset(60, 40));
    await _settle(tester);
    expect(s.offset - offset, const Offset(60, 40));

    // A drag on the board moves it, by whole holes.
    final boardAt = (await b.doc(tester, id))['boardAt']! as List;
    final g = await tester.startGesture(_find(tester, (h, _) => h is BoardHit));
    for (var i = 1; i <= 6; i++) {
      await g.moveBy(Offset(pitch * s.scale * 4 / 6, 0));
      await tester.pump();
    }
    await g.up();
    await _settle(tester);
    final moved = (await b.doc(tester, id))['boardAt']! as List;
    expect((moved[0] as int) - (boardAt[0] as int), inInclusiveRange(3, 5));
    expect(moved[1], boardAt[1]);

    // A drag that starts on a pin moves the pin's part.
    final servoAt = _part(await b.doc(tester, id), 's1')!['at']! as List;
    final pinDrag = await tester.startGesture(_pin(tester, 's1', 'signal'));
    for (var i = 1; i <= 6; i++) {
      await pinDrag.moveBy(Offset(0, pitch * s.scale * 3 / 6));
      await tester.pump();
    }
    await pinDrag.up();
    await _settle(tester);
    final servoNow = _part(await b.doc(tester, id), 's1')!['at']! as List;
    expect(servoNow[0], servoAt[0]);
    expect((servoNow[1] as int) - (servoAt[1] as int), inInclusiveRange(2, 4));

    // A drag the system cancels puts the part back where it was.
    final r1At = _part(await b.doc(tester, id), 'r1')!['at'];
    final cancelled = await tester.startGesture(_body(tester, 'r1'));
    for (var i = 1; i <= 4; i++) {
      await cancelled.moveBy(Offset(pitch * s.scale, 0));
      await tester.pump();
    }
    expect(c.dragging, {'r1'});
    await cancelled.cancel();
    await _settle(tester);
    expect(c.dragging, isNull);
    expect(_part(await b.doc(tester, id), 'r1')!['at'], r1At);
    await _done(tester, b);
  });

  testWidgets('two fingers zoom and never edit, even twisted with a part '
      'selected; a third is ignored and lifting it keeps the pinch; a wheel '
      'pans, with Ctrl zooms; a trackpad pans and zooms', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await b.place(tester, id, 'resistor', 'r1', hole: 'e10');
    await _pump(tester, b, WorkbenchPage(id: id));
    final c = _c(tester);
    final s = _canvas(tester);
    await _tapAt(tester, _body(tester, 'r1'));
    final rot = (_part(await b.doc(tester, id), 'r1')!['rot'] as int?) ?? 0;

    final mid = tester.getCenter(find.byType(WorkbenchCanvas));
    final scale = s.scale;
    final a = await tester.startGesture(mid - const Offset(40, 0));
    final z = await tester.startGesture(mid + const Offset(40, 0));
    await tester.pump();
    await z.moveTo(mid + const Offset(80, 0));
    await a.moveTo(mid - const Offset(80, 0));
    await tester.pump();
    expect(s.scale, closeTo(min(scale * 2, 6), 1e-6));
    // A twist past 45 degrees turns nothing: two fingers only look.
    await z.moveTo(mid + const Offset(0, 80));
    await a.moveTo(mid - const Offset(0, 80));
    await tester.pump();
    final zoomedTo = s.scale;
    final third = await tester.startGesture(mid + const Offset(0, 100));
    await third.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(s.scale, zoomedTo);
    await third.up();
    await tester.pump();
    // The two fingers still down carry the pinch on.
    await z.moveTo(mid + const Offset(0, 120));
    await a.moveTo(mid - const Offset(0, 120));
    await tester.pump();
    expect(s.scale, closeTo(min(zoomedTo * 1.5, 6), 1e-6));
    await a.up();
    await z.up();
    await _settle(tester);
    expect(_part(await b.doc(tester, id), 'r1')!['rot'] ?? 0, rot);
    expect(c.canUndo, isFalse);
    expect(c.selected, {'r1'});

    final wheel = TestPointer(40, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(wheel.hover(mid));
    var before = s.offset;
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, 40)));
    await tester.pump();
    expect(s.offset, before - const Offset(0, 40));
    final zoomed = s.scale;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, -40)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();
    expect(s.scale, closeTo(min(zoomed * 1.1, 6), 1e-6));
    await tester.sendEventToBinding(wheel.removePointer());

    final pad = TestPointer(41, PointerDeviceKind.trackpad);
    final padScale = s.scale;
    before = s.offset;
    await tester.sendEventToBinding(pad.panZoomStart(mid));
    await tester.sendEventToBinding(
      pad.panZoomUpdate(mid, pan: const Offset(30, 0)),
    );
    await tester.pump();
    expect(s.offset, before + const Offset(30, 0));
    await tester.sendEventToBinding(
      pad.panZoomUpdate(mid, pan: const Offset(30, 0), scale: 0.5),
    );
    await tester.sendEventToBinding(pad.panZoomEnd());
    await tester.pump();
    expect(s.scale, closeTo(padScale * 0.5, 1e-6));
    await _done(tester, b);
  });

  testWidgets('the magnifier shows the hole under a finger while the holes '
      'are closer than a finger, and not once zoomed in; a mouse drawing a '
      'wire draws it to the pointer', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester);
    await _pump(tester, b, WorkbenchPage(id: id));
    final c = _c(tester);
    final s = _canvas(tester);
    final magnifier = find.byKey(const ValueKey('workbench-magnifier'));
    expect(pitch * s.scale, lessThan(minTarget));
    await _tapKey(tester, 'workbench-tool-wire');

    var g = await tester.startGesture(_hole(tester, 'c12'));
    await tester.pump();
    expect(magnifier, findsOneWidget);
    await g.cancel();
    await _settle(tester);
    expect(magnifier, findsNothing);
    expect(c.draft, isNull);

    for (var i = 0; i < 12 && pitch * s.scale < minTarget; i++) {
      await _key(tester, LogicalKeyboardKey.equal);
    }
    expect(pitch * s.scale, greaterThanOrEqualTo(minTarget));
    final hole = _find(tester, (_, at) => s.nearestEnd(at)?.end is HoleEnd);
    g = await tester.startGesture(hole);
    await tester.pump();
    expect(magnifier, findsNothing);
    await g.up();
    await _settle(tester);
    expect(c.draft?.from, isA<HoleEnd>());

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    final to = hole + const Offset(90, 60);
    await mouse.addPointer(location: hole);
    await mouse.moveTo(to);
    await tester.pump();
    expect(
      _front(tester).hover,
      to - tester.getTopLeft(find.byType(WorkbenchCanvas)),
    );
    await mouse.removePointer();
    await _done(tester, b);
  });

  testWidgets('a circuit that does not open says why, and a code pane sits '
      'beside the bench with its circuit', (tester) async {
    final b = _Bench();
    await b.open(tester);
    await _pump(tester, b, const WorkbenchPage(id: 'c404'));
    expect(find.byKey(const ValueKey('workbench-error')), findsOneWidget);
    expect(find.byType(WorkbenchCanvas), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);

    final id = await b.circuit(
      tester,
      args: const {'name': 'Coded', 'board': 'uno'},
    );
    for (final size in [const Size(1280, 900), const Size(412, 915)]) {
      await _pump(
        tester,
        b,
        WorkbenchPage(
          id: id,
          codePane: (context, c) => SizedBox(
            key: const ValueKey('code-pane'),
            width: 200,
            height: 120,
            child: Text('code for ${c.name}'),
          ),
        ),
        size: size,
      );
      expect(find.text('code for Coded'), findsOneWidget);
      expect(find.byType(WorkbenchCanvas), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await _settle(tester, rounds: 2);
    }
    await b.close(tester);
  });

  testWidgets('the list renames a circuit from its menu, a long press deletes '
      'it, and a lesson\'s copy says where it came from', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.circuit(tester, args: const {'lesson': 'uno-02'});
    await _pump(tester, b, const WorkbenchListPage());
    final row = find.byKey(ValueKey('workbench-circuit-$id'));
    expect(row, findsOneWidget);
    expect(tester.widget<OmniListRow>(row).subtitle, contains('from '));

    await _tapKey(tester, 'workbench-circuit-more-$id');
    await _tapKey(tester, 'workbench-circuit-rename');
    await tester.enterText(find.byKey(const ValueKey('prompt-field')), 'Mine');
    await _tapKey(tester, 'prompt-save');
    final list = await b.call(tester, 'sim.list');
    expect(((list['circuits']! as List).single as Map)['name'], 'Mine');
    expect(find.text('Mine'), findsOneWidget);

    // Cancelled first, then confirmed.
    await tester.longPress(row);
    await _settle(tester);
    await tester.tapAt(const Offset(5, 5));
    await _settle(tester);
    expect((await b.call(tester, 'sim.list'))['circuits'], hasLength(1));
    await tester.longPress(row);
    await _settle(tester);
    await _tapKey(tester, 'confirm');
    expect((await b.call(tester, 'sim.list'))['circuits'], isEmpty);
    expect(find.byKey(const ValueKey('workbench-none')), findsOneWidget);
    await _done(tester, b);
  });

  testWidgets('Open in the workbench makes a copy of the lesson and opens it '
      'on the bench', (tester) async {
    final b = _Bench();
    await b.open(tester);
    await _pump(
      tester,
      b,
      Scaffold(body: OpenOnWorkbench(args: () => {'lesson': 'uno-02'})),
    );
    await tester.tap(find.text('Open in the workbench'));
    await _settle(tester);
    await _until(
      tester,
      () => find.byType(WorkbenchCanvas).evaluate().isNotEmpty,
    );
    await _until(tester, () => _c(tester).ready);
    final list = await b.call(tester, 'sim.list');
    final made = (list['circuits']! as List).single as Map;
    expect(_c(tester).id, made['id']);
    expect(_c(tester).doc!.parts, isNotEmpty);
    expect(made['from'], isNotNull);
    await _done(tester, b);
  });
}
