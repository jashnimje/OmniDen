// The end-to-end pass over the workbench: a lesson with no parts runs,
// every board is offered, code is written and run on any board, a sample
// runs on an ESP32 bench, parts that have no strip land on open ground,
// and the simulated Wi-Fi, browser, MQTT broker and Bluetooth phone.
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/theme.dart';
import 'package:omniden_app/ui/tools/tool_providers.dart';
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
    home = await Directory.systemTemp.createTemp('omni_bench_verify');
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

  Future<String> create(WidgetTester tester, Map<String, Object?> args) async {
    final r = await call(tester, 'sim.new', args);
    return '${(r['circuit'] as Map)['id']}';
  }

  Future<void> close(WidgetTester tester) => tester.runAsync(() async {
    await engine.close();
    await home.delete(recursive: true);
  });
}

/// The app's assets read from the package, as the bundle reads them.
class _FileBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(File(key).readAsBytesSync());

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      File(key).readAsStringSync();
}

Future<void> _settle(WidgetTester tester, {int rounds = 30}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Runs the simulator on for [ms] of fake time, a frame at a time.
Future<void> _run(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 17) {
    await tester.pump(const Duration(milliseconds: 17));
  }
  await _settle(tester, rounds: 3);
}

Future<void> _pump(
  WidgetTester tester,
  _Bench b,
  String id, {
  Size size = const Size(1280, 1000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        engineConnectionProvider.overrideWithValue(b.client),
        workbenchSimHostProvider.overrideWithValue(LocalSimHost.new),
        sampleBundleProvider.overrideWithValue(_FileBundle()),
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

Future<void> _done(WidgetTester tester, _Bench b) async {
  await tester.pumpWidget(const SizedBox());
  await _settle(tester, rounds: 2);
  await b.close(tester);
}

WorkbenchController _c(WidgetTester tester) => (tester.state(
  find.byType(WorkbenchCanvas),
) as WorkbenchCanvasState).widget.controller;

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key).first);
  await tester.pump();
  await tester.tap(_key(key).first);
  await _settle(tester);
}

Future<void> _wait(WidgetTester tester, bool Function() ok) async {
  for (var i = 0; i < 80 && !ok(); i++) {
    await _settle(tester, rounds: 3);
  }
  expect(ok(), isTrue);
}

Future<void> _openTools(WidgetTester tester, String tool) async {
  if (_key('workbench-tools-panel').evaluate().isEmpty) {
    await _tap(tester, 'workbench-tools');
  }
  await _tap(tester, 'workbench-tool-$tool');
}

void main() {
  testWidgets('a lesson that needs no parts, the built-in LED, keeps its run '
      'controls on an empty bench', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.create(tester, {'lesson': 'uno-01'});
    await _pump(tester, b, id, size: const Size(412, 900));
    expect(_c(tester).doc!.parts, isEmpty);
    expect(_key('sim-run'), findsOneWidget);
    expect(_key('workbench-add'), findsOneWidget, reason: 'Parts stay near');
    await _tap(tester, 'sim-run');
    await _run(tester, 1500);
    expect(_c(tester).sim!.timeNs, greaterThan(0));
    await _done(tester, b);
  });

  testWidgets('the board picker offers every board the simulator runs, and '
      'an empty bench moves to the ESP32', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.create(tester, {'board': 'uno'});
    await _pump(tester, b, id);
    await _tap(tester, 'workbench-more');
    await _tap(tester, 'workbench-more-board');
    for (final board in boards.keys) {
      expect(_key('workbench-board-$board'), findsOneWidget, reason: board);
    }
    await _tap(tester, 'workbench-board-esp32');
    await _wait(tester, () => _c(tester).doc!.board == 'esp32');
    await _done(tester, b);
  });

  testWidgets('parts that find no free strip land on open ground, never on '
      'one another', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.create(tester, {'board': 'uno'});
    await _pump(tester, b, id);
    await _tap(tester, 'workbench-add');
    await tester.enterText(
      find.descendant(
        of: _key('workbench-library-search'),
        matching: find.byType(EditableText),
      ),
      'relay module',
    );
    await _settle(tester);
    for (var i = 0; i < 3; i++) {
      await _tap(tester, 'workbench-part-relay_module');
    }
    final parts = _c(tester).doc!.parts;
    expect(parts, hasLength(3));
    for (final p in parts) {
      for (final q in parts) {
        if (p.id == q.id) continue;
        final x = partGround(p), y = partGround(q);
        final over = x.l <= y.r && y.l <= x.r && x.t <= y.b && y.t <= x.b;
        expect(over, isFalse, reason: '${p.id} on ${q.id}');
      }
    }
    await _done(tester, b);
  });

  testWidgets('Edit the code writes a sketch for the bench and runs it on '
      'Done, and code that does not compile shows its line with the way '
      'back into the editor', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.create(tester, {'board': 'esp32'});
    await _pump(tester, b, id);
    await _tap(tester, 'workbench-more');
    await _tap(tester, 'workbench-more-code');
    expect(find.text('Edit the code'), findsOneWidget);
    await tester.enterText(
      _key('editor-text'),
      'void setup() {\n  Serial.begin(115200);\n  Serial.println("bench ok");\n}\n'
      'void loop() {}\n',
    );
    await _tap(tester, 'editor-done');
    final c = _c(tester);
    await _wait(tester, () => c.program.sketch?.contains('bench ok') ?? false);
    expect(c.program.label, 'Your code');
    await _run(tester, 400);
    expect(c.sim!.serialText, contains('bench ok'));

    // A slip: the banner names the line, and Edit the code reopens it.
    await _tap(tester, 'workbench-more');
    await _tap(tester, 'workbench-more-code');
    await tester.enterText(_key('editor-text'), 'void setup() {\n  foo(;\n}\n');
    await _tap(tester, 'editor-done');
    await _wait(tester, () => c.sim?.sketchProblem != null);
    expect(_key('workbench-code-problem'), findsOneWidget);
    expect(
      find.descendant(
        of: _key('workbench-code-problem'),
        matching: find.textContaining('Line 2'),
      ),
      findsOneWidget,
    );
    await _openTools(tester, 'serial');
    expect(_key('workbench-code-view'), findsOneWidget);
    await _done(tester, b);
  });

  testWidgets('a sample picked as the program of an ESP32 bench runs its '
      'source there', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.create(tester, {'board': 'esp32'});
    await _pump(tester, b, id);
    await _tap(tester, 'workbench-more');
    await _tap(tester, 'workbench-more-program');
    await tester.scrollUntilVisible(
      _key('workbench-program-sample-blink'),
      300,
      scrollable: find
          .descendant(
            of: _key('workbench-program-sheet'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await _tap(tester, 'workbench-program-sample-blink');
    final c = _c(tester);
    await _wait(tester, () => c.program.sketch != null);
    expect(c.program.hex, isNull, reason: 'no compiled program for an ESP32');
    expect(c.program.label, 'Sample: Blink an LED');
    await _tap(tester, 'sim-run');
    await _run(tester, 300);
    expect(c.sim!.sketchProblem, isNull);
    expect(c.sim!.serialText, contains('Blink started'));
    await _done(tester, b);
  });

  testWidgets('the Network tool: the board on the Wi-Fi, its page in the '
      'browser and a link on it that lights the LED', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.create(tester, {'lesson': 'esp32-07'});
    await _pump(tester, b, id);
    await _tap(tester, 'sim-run');
    await _run(tester, 2500);
    await _openTools(tester, 'network');
    expect(
      find.descendant(
        of: _key('sim-network-wifi'),
        matching: find.textContaining('On Home at 192.168.1.'),
      ),
      findsOneWidget,
    );
    await _tap(tester, 'sim-browser-go');
    await _run(tester, 300);
    expect(
      tester.widget<Text>(_key('sim-browser-status')).data,
      startsWith('200 from http://192.168.1.'),
    );
    expect(
      tester.widget<SelectableText>(_key('sim-browser-text')).data,
      contains('The light is off.'),
    );
    final c = _c(tester);
    final led = c.sim!.wiring.parts.keys.firstWhere((p) => p.startsWith('led'));
    double amps() => c.sim!.amps[led] ?? 0;
    expect(amps(), lessThan(0.001));
    // The page's On link, as a person taps it.
    final on = find.descendant(
      of: _key('sim-browser-page'),
      matching: find.text('On'),
    );
    await tester.ensureVisible(on);
    await tester.tap(on);
    await _run(tester, 300);
    expect(amps(), greaterThan(0.001), reason: 'the LED lit from the page');
    await _done(tester, b);
  });

  testWidgets('the Network tool: a message published to the broker reaches '
      'the board, and the board\'s answer is listed', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.create(tester, {'lesson': 'esp32-08'});
    await _pump(tester, b, id);
    await _tap(tester, 'sim-run');
    await _run(tester, 500);
    // The lesson asks for the broker's password over serial.
    await _openTools(tester, 'serial');
    await tester.enterText(
      find.descendant(
        of: _key('sim-serial-input'),
        matching: find.byType(EditableText),
      ),
      'den-broker-1',
    );
    await _tap(tester, 'sim-serial-send');
    await _run(tester, 3000);
    await _openTools(tester, 'network');
    expect(
      tester.widget<Text>(_key('sim-mqtt-status')).data,
      startsWith('The board is on the broker at broker.local.'),
    );
    // It serves no pages, so the browser keeps out of the way.
    expect(_key('sim-browser-address'), findsNothing);
    await tester.enterText(
      find.descendant(
        of: _key('sim-mqtt-topic'),
        matching: find.byType(EditableText),
      ),
      'den/light/set',
    );
    await tester.enterText(
      find.descendant(
        of: _key('sim-mqtt-payload'),
        matching: find.byType(EditableText),
      ),
      'on',
    );
    await _tap(tester, 'sim-mqtt-send');
    await _run(tester, 500);
    final broker = _c(tester).sim!.network!['broker']! as Map;
    final messages = [
      for (final m in broker['messages']! as List)
        '${(m as Map)['from']} ${m['topic']} ${m['payload']}',
    ];
    expect(messages, contains('lesson den/light/set on'));
    expect(messages.last, 'board den/light/state on');
    await _done(tester, b);
  });

  testWidgets('the Network tool: the phone connects over Bluetooth LE and '
      'writes to the LED', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.create(tester, {'lesson': 'esp32-09'});
    await _pump(tester, b, id);
    await _tap(tester, 'sim-run');
    await _run(tester, 1000);
    await _openTools(tester, 'network');
    expect(_key('sim-ble-board'), findsOneWidget);
    await _tap(tester, 'sim-ble-connect');
    await _run(tester, 300);
    final c = _c(tester);
    expect((c.sim!.network!['ble']! as Map)['connected'], isTrue);
    final write = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('sim-ble-write-'),
    );
    expect(write, findsOneWidget);
    await tester.enterText(
      find.descendant(of: write, matching: find.byType(EditableText)),
      '1',
    );
    final send = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('sim-ble-send-'),
    );
    await tester.ensureVisible(send);
    await tester.tap(send);
    await _run(tester, 300);
    expect(c.sim!.serialText, contains('LED on'));
    await _done(tester, b);
  });

  testWidgets('on a phone the library shows a good few parts at once, and '
      'Layers stays in reach with a part selected', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.create(tester, {'board': 'uno'});
    await _pump(tester, b, id, size: const Size(412, 900));
    await _tap(tester, 'workbench-add');
    final library = tester.getRect(_key('workbench-library'));
    final shown = find
        .byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('workbench-part-'),
        )
        .hitTestable()
        .evaluate()
        .where(
          (e) => library.contains(tester.getCenter(find.byWidget(e.widget))),
        );
    expect(shown.length, greaterThanOrEqualTo(6));
    await _tap(tester, 'workbench-part-led');
    expect(_c(tester).selected, {'led1'});
    await _tap(tester, 'workbench-library-close');
    await _tap(tester, 'workbench-bar-more');
    await _tap(tester, 'workbench-bar-layers');
    expect(_key('workbench-layers'), findsOneWidget);
    await _done(tester, b);
  });

  testWidgets('a pan or a pinch moves the bench\'s layers without painting '
      'them again', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.create(tester, {'lesson': 'esp32-07'});
    await _pump(tester, b, id);
    final back = WorkbenchBackPainter.paints;
    final parts = WorkbenchPainter.stillPaints;
    final canvas = tester.getRect(find.byType(WorkbenchCanvas));
    // A drag on empty ground, away from the drawing, pans.
    final gesture = await tester.startGesture(
      canvas.topLeft + const Offset(8, 8),
    );
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(12, 6));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    final view =
        (tester.state(find.byType(WorkbenchCanvas)) as WorkbenchCanvasState);
    expect(view.offset, isNot(Offset.zero));
    view.zoomBy(1.25);
    await tester.pump();
    expect(WorkbenchBackPainter.paints, back);
    expect(WorkbenchPainter.stillPaints, parts);
    await _done(tester, b);
  });

  testWidgets('a pan over a busy bench builds none of its layers and paints '
      'only the marks', (tester) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.create(tester, {'name': 'Busy bench', 'board': 'uno'});
    final kinds = [
      for (final k in partKinds) k.id,
      for (var i = 0; i < 8; i++) i.isEven ? 'led' : 'resistor',
    ];
    for (final k in kinds) {
      await b.call(tester, 'sim.place', {'id': id, 'kind': k});
    }
    await b.call(tester, 'sim.wire', {
      'id': id,
      'from': 'board.D2',
      'to': 'a1',
    });
    await _pump(tester, b, id, size: const Size(412, 900));
    expect(_c(tester).doc!.parts.length, greaterThanOrEqualTo(32));
    final view =
        (tester.state(find.byType(WorkbenchCanvas)) as WorkbenchCanvasState);
    final corner = tester.getTopLeft(find.byType(WorkbenchCanvas));
    expect(view.hitAt(view.toDrawing(const Offset(8, 8))), isA<EmptyHit>());
    final builds = WorkbenchCanvasState.layerBuilds;
    final back = WorkbenchBackPainter.paints;
    final parts = WorkbenchPainter.stillPaints;
    final marks = WorkbenchPainter.marksPaints;
    final offset = view.offset;
    final gesture = await tester.startGesture(corner + const Offset(8, 8));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(14, 5));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    // A wheel pans the same way.
    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: corner + const Offset(40, 40),
        scrollDelta: const Offset(0, 30),
      ),
    );
    await tester.pump();
    expect(view.offset, isNot(offset));
    expect(WorkbenchCanvasState.layerBuilds, builds, reason: 'no rebuild');
    expect(WorkbenchBackPainter.paints, back, reason: 'board and wires');
    expect(WorkbenchPainter.stillPaints, parts, reason: 'the parts');
    // The marks follow the view, a frame at a time.
    expect(WorkbenchPainter.marksPaints, greaterThan(marks));
    // The layers are where the view puts them: a part's body moved with
    // the pan.
    final layer = tester
        .renderObjectList<RenderBox>(find.byType(CustomPaint))
        .firstWhere((r) => r.size == _c(tester).layout!.size);
    expect(
      layer.localToGlobal(Offset.zero),
      offsetMoreOrLessEquals(
        tester.getTopLeft(find.byType(WorkbenchCanvas)) + view.offset,
      ),
    );
    await _done(tester, b);
  });

  testWidgets('with the keyboard up under the parts\' search, a phone\'s '
      'bench gives up the banner and the hint, never overflowing', (
    tester,
  ) async {
    final b = _Bench();
    await b.open(tester);
    final id = await b.create(tester, {'board': 'uno'});
    for (final k in ['relay', 'bme280']) {
      await b.call(tester, 'sim.place', {'id': id, 'kind': k});
    }
    await _pump(tester, b, id, size: const Size(412, 900));
    await _wait(tester, () => _key('workbench-problems').evaluate().isNotEmpty);
    await _tap(tester, 'workbench-add');
    tester.view.viewInsets = const FakeViewPadding(bottom: 340);
    addTearDown(tester.view.resetViewInsets);
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(_key('workbench-problems'), findsNothing);
    expect(_key('workbench-tool-hint'), findsNothing);
    expect(_key('workbench-tool-switch'), findsOneWidget);
    tester.view.resetViewInsets();
    await _settle(tester);
    expect(_key('workbench-problems'), findsOneWidget);
    expect(_key('workbench-tool-hint'), findsOneWidget);
    await _done(tester, b);
  });

  for (final board in boards.keys) {
    testWidgets('the blink sample runs on a $board bench', (tester) async {
      final b = _Bench();
      await b.open(tester);
      final id = await b.create(tester, {'board': board});
      await _pump(tester, b, id);
      await _tap(tester, 'workbench-more');
      await _tap(tester, 'workbench-more-program');
      await tester.scrollUntilVisible(
        _key('workbench-program-sample-blink'),
        300,
        scrollable: find
            .descendant(
              of: _key('workbench-program-sheet'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await _tap(tester, 'workbench-program-sample-blink');
      final c = _c(tester);
      await _wait(tester, () => !c.program.isEmpty);
      await _tap(tester, 'sim-run');
      await _run(tester, 300);
      expect(c.sim!.error, isNull);
      expect(c.sim!.sketchProblem, isNull);
      expect(c.sim!.serialText, contains('Blink started'));
      await _done(tester, b);
    });
  }
}
