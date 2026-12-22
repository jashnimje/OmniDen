// The workbench's frame time and the simulator's speed on a phone, with
// 32 parts on the bench. Run it in profile mode:
//
//   flutter drive --profile --no-dds \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/workbench_perf_test.dart -d emulator-5554
//
// The frame timings and the real-time factors print as "PERF ..." lines.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:omniden_app/ui/workbench/part_library.dart';
import 'package:omniden_app/ui/workbench/workbench_canvas.dart';
import 'package:omniden_app/ui/workbench/workbench_controller.dart';

import 'smoke_app.dart';

WorkbenchController _c(WidgetTester tester) => (tester.state(
  find.byType(WorkbenchCanvas),
) as WorkbenchCanvasState).widget.controller;

/// Frame timings while [body] runs, printed as one PERF line: the
/// average and the 90th and 99th percentile of build and raster time,
/// and the share of frames over a 60 Hz budget.
Future<void> _frames(String what, Future<void> Function() body) async {
  final timings = <FrameTiming>[];
  void take(List<FrameTiming> t) => timings.addAll(t);
  SchedulerBinding.instance.addTimingsCallback(take);
  await body();
  await Future<void>.delayed(const Duration(milliseconds: 500));
  SchedulerBinding.instance.removeTimingsCallback(take);
  String stats(Iterable<Duration> ds) {
    final ms = [for (final d in ds) d.inMicroseconds / 1000]..sort();
    if (ms.isEmpty) return 'none';
    double at(double q) => ms[((ms.length - 1) * q).round()];
    final avg = ms.reduce((a, b) => a + b) / ms.length;
    return 'avg ${avg.toStringAsFixed(1)} p90 ${at(0.9).toStringAsFixed(1)} '
        'p99 ${at(0.99).toStringAsFixed(1)} ms';
  }

  final over = timings.where((t) => t.totalSpan.inMicroseconds > 16667).length;
  debugPrint(
    'PERF $what: ${timings.length} frames, '
    'frame ${stats(timings.map((t) => t.totalSpan))}, '
    'build ${stats(timings.map((t) => t.buildDuration))}, '
    'raster ${stats(timings.map((t) => t.rasterDuration))}, '
    '${timings.isEmpty ? 0 : (100 * over / timings.length).toStringAsFixed(1)}% over 16.7 ms',
  );
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('32 parts: panning, zooming and a long run', (tester) async {
    final app = await SmokeApp.open(tester);
    addTearDown(app.close);
    final r = await app.ok('sim.new', {'name': 'Busy bench', 'board': 'uno'});
    final id = '${(r['circuit']! as Map)['id']}';
    final kinds = [
      for (final e in libraryEntries) e.kind,
      for (var i = 0; i < 8; i++) i.isEven ? 'led' : 'resistor',
    ];
    for (final k in kinds) {
      await app.ok('sim.place', {'id': id, 'kind': k});
    }
    final hex = await app.real(
      () => rootBundle.loadString('assets/samples/blink/uno.hex'),
    );
    await app.ok('sim.program', {'id': id, 'hex': hex, 'label': 'Blink'});
    // A wire per LED so the run lights something.
    await app.ok('sim.wire', {'id': id, 'from': 'board.D2', 'to': 'a1'});
    await app.launch(firstRunDone: true);
    await app.openTab('make');
    await app.tapKey('make-workbench');
    await app.tapKey('workbench-circuit-$id');
    await app.waitFor(find.byType(WorkbenchCanvas), seconds: 30);
    await app.waitUntil(() => _c(tester).ready, what: 'the bench opened');
    expect(_c(tester).doc!.parts.length, greaterThanOrEqualTo(32));
    await app.tapKey('sim-run');
    await app.settle();
    final s0 = _c(tester).sim!;
    debugPrint(
      'PERF state wants ${s0.wantsRun} running ${s0.running} '
      'error ${s0.error} halted ${s0.halted} '
      'life ${WidgetsBinding.instance.lifecycleState}',
    );

    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
    final canvas = find.byType(WorkbenchCanvas);
    final view = tester.state<WorkbenchCanvasState>(canvas);
    // The drags start on open ground at the bench's corner, so they pan
    // rather than move a part or the board.
    final from = tester.getTopLeft(canvas) + const Offset(12, 12);
    final doc = _c(tester).doc;
    var panned = 0;
    expect(view.hitAt(view.toDrawing(const Offset(12, 12))), isA<EmptyHit>());
    await _frames('pan_32_parts_running', () async {
      for (var i = 0; i < 6; i++) {
        final before = view.offset;
        await tester.timedDragFrom(
          from,
          Offset(i.isEven ? 160 : -160, i.isEven ? 60 : -60),
          const Duration(milliseconds: 600),
        );
        if (view.offset != before) panned++;
      }
    });
    expect(identical(_c(tester).doc, doc), isTrue, reason: 'nothing moved');
    debugPrint('PERF pan: $panned of 6 drags moved the view');
    expect(panned, 6);

    await _frames('idle_32_parts_running', () async {
      await Future<void>.delayed(const Duration(seconds: 5));
    });

    final sim = _c(tester).sim!;
    final t0 = sim.timeNs;
    final w0 = DateTime.now();
    await Future<void>.delayed(const Duration(seconds: 5));
    debugPrint(
      'PERF 1x achieved ${sim.achieved.toStringAsFixed(2)}, '
      '${((sim.timeNs - t0) / 1e6 / DateTime.now().difference(w0).inMilliseconds).toStringAsFixed(2)} x real time over 5 s',
    );

    // Ten times speed for a minute: ten minutes of the circuit.
    sim.setSpeed(10);
    final t1 = sim.timeNs;
    final w1 = DateTime.now();
    await _frames('long_run_10x_32_parts', () async {
      await Future<void>.delayed(const Duration(seconds: 60));
    });
    debugPrint(
      'PERF 10x achieved ${sim.achieved.toStringAsFixed(2)}, '
      '${((sim.timeNs - t1) / 1e6 / DateTime.now().difference(w1).inMilliseconds).toStringAsFixed(2)} x real time over 60 s, '
      'simulated ${(sim.timeNs / 1e9).toStringAsFixed(0)} s, '
      '${sim.problems.length} problems',
    );
    unawaited(sim.measureSpeed());
    for (var i = 0; i < 40 && sim.measured == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    debugPrint('PERF flat out ${sim.measured}');
    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fadePointers;
  });
}
