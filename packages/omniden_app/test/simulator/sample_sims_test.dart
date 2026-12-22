import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/tools/samples/sample_index.dart';
import 'package:omniden_app/ui/simulator/breadboard_layout.dart';
import 'package:omniden_app/ui/simulator/sample_simulator.dart';
import 'package:omniden_app/ui/simulator/schematic.dart';
import 'package:omniden_app/ui/shell/links.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/theme.dart';
import 'package:omniden_app/ui/tools/tool_providers.dart';
import 'package:omniden_sim/omniden_sim.dart' as sim_ show Simulation;
import 'package:omniden_sim/omniden_sim.dart' show loadCircuit;

class _FileBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(File(key).readAsBytesSync());

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      File(key).readAsStringSync();
}

final _samples = parseSampleIndex(
  File('assets/samples/index.json').readAsStringSync(),
);

/// Every sample with a board the simulator has a chip model for.
final _simulated = [
  for (final s in _samples)
    for (final b in s.boards)
      if (canSimulate(b)) (s, b),
];

void main() {
  test('the Uno and Nano samples are the ones with a chip model', () {
    expect(_simulated, isNotEmpty);
    expect(canSimulate('uno'), isTrue);
    expect(canSimulate('nano'), isTrue);
    for (final b in ['esp32', 'esp8266', 'pico_w']) {
      expect(canSimulate(b), isFalse, reason: b);
    }
  });

  test('a sample link can open its simulator, and full screen', () {
    for (final link in const [
      SampleLink('blink', simulate: true),
      SampleLink('blink', simulate: true, fullScreen: true),
    ]) {
      final back = ShellLink.parse(link.location)! as SampleLink;
      expect(back.id, 'blink');
      expect(back.simulate, isTrue);
      expect(back.fullScreen, link.fullScreen);
    }
    expect(const SampleLink('blink').location, '/make/sample/blink');
  });

  test('a circuit note is its opening comment', () {
    expect(
      circuitNote('# A knob stands in.\nformat: 1\n'),
      'A knob stands in.',
    );
    expect(circuitNote('format: 1\n# later\n'), isNull);
  });

  for (final (sample, board) in _simulated) {
    test('${sample.id} on the $board: its circuit validates and its program '
        'loads and runs', () async {
      final text = File(sampleCircuitAsset(sample)).readAsStringSync();
      final load = loadCircuit(text);
      expect(load.issues, isEmpty, reason: '${load.issues}');
      expect(load.circuit!.board, board);
      final hex = File(sampleHexAsset(sample, board)).readAsStringSync();
      final sim = sim_.Simulation(load.circuit!, hex: hex);
      sim.runFor(const Duration(milliseconds: 50));
      expect(sim.chip!.halted, isNull);
      expect(sim.chip!.instructions, greaterThan(1000));
      // Both drawings lay out without throwing, and every pin has a place.
      final bb = BreadboardLayout.of(load.circuit!, sim.wiring);
      expect(bb.size.width, greaterThan(0));
      for (final p in bb.parts) {
        expect(p.pins.keys, containsAll(p.kind.pins.map((d) => d.name)));
      }
      final sch = SchematicLayout.of(load.circuit!, sim.wiring);
      expect(sch.parts.length, load.circuit!.parts.length);
      await sim.dispose();
    });
  }

  testWidgets('Simulate opens the block on the Uno and on the ESP32, whose '
      'source runs on the interpreter', (tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final blink = _samples.firstWhere((s) => s.id == 'blink');
    Widget page(String board) => ProviderScope(
      overrides: [sampleBundleProvider.overrideWithValue(_FileBundle())],
      child: MaterialApp(
        theme: omniTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SampleSimulator(
              sample: blink,
              board: board,
              host: LocalSimHost.new,
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(page('esp32'));
    expect(find.byKey(const ValueKey('sample-sim-coming')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('sample-simulate')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('simulator-block')), findsOneWidget);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 17));
    }
    expect(find.byKey(const ValueKey('sim-breadboard')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    await tester.pumpWidget(page('uno'));
    await tester.tap(find.byKey(const ValueKey('sample-simulate')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('simulator-block')), findsOneWidget);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 17));
    }
    expect(find.byKey(const ValueKey('sim-breadboard')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
