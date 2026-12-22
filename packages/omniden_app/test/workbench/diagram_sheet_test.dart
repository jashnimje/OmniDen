import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/automations/share_automation.dart'
    show pickSharedFileProvider, shareOutProvider;
import 'package:omniden_app/ui/design/design.dart' show OmniButton;
import 'package:omniden_app/ui/simulator/breadboard_layout.dart';
import 'package:omniden_app/ui/simulator/schematic.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/theme.dart';
import 'package:omniden_app/ui/workbench/workbench_canvas.dart';
import 'package:omniden_app/ui/workbench/workbench_controller.dart';
import 'package:omniden_app/ui/workbench/workbench_page.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_sim/omniden_sim.dart';

/// An LED on an Uno, and a 7-segment display with no model yet.
final _diagram = jsonEncode({
  'version': 1,
  'author': 'A Learner',
  'editor': 'wokwi',
  'parts': [
    {'type': 'wokwi-arduino-uno', 'id': 'uno', 'top': 160, 'left': 0},
    {
      'type': 'wokwi-led',
      'id': 'led1',
      'left': 100,
      'top': 50,
      'attrs': {'color': 'green'},
    },
    {'type': 'wokwi-7segment', 'id': 'seg1', 'left': 200, 'top': 0},
  ],
  'connections': [
    ['led1:A', 'uno:13', 'green', <Object?>[]],
    ['led1:C', 'uno:GND.1', 'black', <Object?>[]],
    ['seg1:A', 'uno:2', 'green', <Object?>[]],
  ],
});

class _Shared {
  String? fileName;
  String? text;
}

void main() {
  test('a part with no model yet is drawn on the bench and in the '
      'schematic, as a box with no pins', () async {
    final doc = importDiagramText(_diagram).doc;
    final circuit = doc.toCircuit();
    final sim = Simulation(circuit);
    final bench = BreadboardLayout.ofBench(doc, sim.wiring, circuit: circuit);
    final seg = bench.parts.firstWhere((p) => p.id == 'seg1');
    expect(seg.pins, isEmpty);
    expect(seg.body.width, greaterThan(0));
    final schematic = SchematicLayout.of(circuit, sim.wiring);
    expect(schematic.parts.map((p) => p.id), contains('seg1'));
    await sim.dispose();
  });

  late Directory home;
  late OmniEngine engine;
  late EngineClient client;

  Future<void> open(WidgetTester tester) => tester.runAsync(() async {
    home = await Directory.systemTemp.createTemp('omni_diagram_sheet');
    engine = await OmniEngine.open(home: home, secrets: InMemorySecretStore());
    client = InProcessEngineClient(engine);
  });

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await tester.runAsync(() async {
      await engine.close();
      await home.delete(recursive: true);
    });
  }

  Future<void> settle(WidgetTester tester, {int rounds = 30}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<String> circuit(
    WidgetTester tester,
    String command,
    Map<String, Object?> args,
  ) async {
    late Map<String, Object?> r;
    await tester.runAsync(() async => r = await client.call(command, args));
    expect(r['ok'], isTrue, reason: '$r');
    return '${(r['circuit']! as Map)['id']}';
  }

  Future<_Shared> pump(WidgetTester tester, String id, {String? pick}) async {
    final shared = _Shared();
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineConnectionProvider.overrideWithValue(client),
          workbenchSimHostProvider.overrideWithValue(LocalSimHost.new),
          pickSharedFileProvider.overrideWithValue(() async => pick),
          shareOutProvider.overrideWithValue(({
            required fileName,
            required text,
            required asFile,
            required subject,
          }) async {
            shared
              ..fileName = fileName
              ..text = text;
          }),
        ],
        child: MaterialApp(
          theme: omniTheme(),
          scaffoldMessengerKey: messengerKey,
          home: WorkbenchPage(id: id),
        ),
      ),
    );
    await settle(tester);
    return shared;
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)).last);
    await settle(tester);
  }

  WorkbenchController controller(WidgetTester tester) => (tester.state(
    find.byType(WorkbenchCanvas).last,
  ) as WorkbenchCanvasState).widget.controller;

  testWidgets('Import a circuit: a chosen diagram.json shows what has no '
      'model yet in one sheet, then opens as a new circuit, which exports '
      'back as it came', (tester) async {
    await open(tester);
    final first = await circuit(tester, 'sim.new', {'name': 'Mine'});
    final shared = await pump(tester, first, pick: _diagram);

    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-import');
    expect(find.text('Import a circuit'), findsWidgets);
    await tapKey(tester, 'diagram-import-pick');
    await tapKey(tester, 'diagram-import-commit');

    // The warnings come before the circuit opens.
    expect(find.byKey(const ValueKey('diagram-import-open')), findsOneWidget);
    expect(
      find.textContaining('No model yet for wokwi-7segment'),
      findsOneWidget,
    );
    expect(find.byType(WorkbenchCanvas), findsOneWidget);
    await tapKey(tester, 'diagram-import-open');
    await settle(tester, rounds: 60);

    final c = controller(tester);
    expect(c.id, isNot(first));
    expect(c.doc!.part('led1')!.kind, 'led');
    expect(c.doc!.part('seg1')!.kind, placeholderKindId);
    expect(
      {for (final n in c.doc!.nets()) n.pins.join(' ')},
      {'board.D13 led1.anode', 'board.GND led1.cathode'},
    );

    // Export with nothing changed: no warnings, the file as it came.
    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-export');
    expect(shared.fileName, 'diagram.json');
    expect(jsonDecode(shared.text!), jsonDecode(_diagram));
    await close(tester);
  });

  testWidgets('Import a circuit refuses text that is no circuit, in plain '
      'words', (tester) async {
    await open(tester);
    final id = await circuit(tester, 'sim.new', {'name': 'Mine'});
    await pump(tester, id);
    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-import');
    // Import waits for a file or text.
    final commit = tester.widget<OmniButton>(
      find.byKey(const ValueKey('diagram-import-commit')),
    );
    expect(commit.onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('diagram-import-text')),
      'hello',
    );
    await settle(tester, rounds: 3);
    await tapKey(tester, 'diagram-import-commit');
    expect(find.byKey(const ValueKey('diagram-import-error')), findsOneWidget);
    expect(
      find.textContaining('neither diagram.json nor a circuit file'),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('Export as diagram.json says first what has no place there, '
      'then shares the file', (tester) async {
    await open(tester);
    final id = await circuit(tester, 'sim.new', {'name': 'Diode'});
    await tester.runAsync(
      () => client.call('sim.place', {
        'id': id,
        'kind': 'diode',
        'part': 'd1',
        'hole': 'e10',
      }),
    );
    final shared = await pump(tester, id);
    await tapKey(tester, 'workbench-more');
    await tapKey(tester, 'workbench-more-export');
    expect(shared.text, isNull);
    expect(find.byKey(const ValueKey('diagram-export-warning-0')), findsOne);
    expect(find.textContaining('no type for Diode 1'), findsOneWidget);
    await tapKey(tester, 'diagram-export-share');
    expect(shared.fileName, 'diagram.json');
    final json = jsonDecode(shared.text!) as Map;
    expect(diagramProblems(json), isEmpty);
    expect('${json['parts']}', isNot(contains('d1')));
    await close(tester);
  });
}
