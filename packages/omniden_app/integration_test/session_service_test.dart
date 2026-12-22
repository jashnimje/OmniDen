// Sessions on Android: the engine in the connectedDevice foreground service
// runs the workbench's session, and its frames reach the screen as engine
// events over the service's data channel. Run it in profile mode on an
// emulator or a phone:
//
//   flutter drive --profile --no-dds \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/session_service_test.dart -d emulator-5556
//
// The frame cost prints as "PERF ..." lines: the service, and an isolate in
// the app's own process running the same session code, side by side.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/api/local_sessions.dart';
import 'package:omniden_app/api/session_calls.dart';
import 'package:omniden_app/service/foreground_runtime.dart';
import 'package:omniden_app/service/engine_link.dart';
import 'package:omniden_app/service/service_engine_client.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/theme.dart';
import 'package:omniden_app/ui/workbench/workbench_canvas.dart';
import 'package:omniden_app/ui/workbench/workbench_controller.dart';
import 'package:omniden_app/ui/workbench/workbench_page.dart';
import 'package:omniden_engine/omniden_engine.dart';

/// Every call and every session event the screen gets, counted.
class _Watched implements EngineClient {
  _Watched(this.inner) {
    _sub = inner.events.listen((e) {
      if (e['event'] != sessionEventName) return;
      if (e['kind'] == SessionKind.frame) {
        frames++;
        frameBytes += jsonEncode(e).length;
        lastFrame = e;
      }
      _events.add(e);
    });
  }

  final EngineClient inner;
  late final StreamSubscription<Map<String, Object?>> _sub;
  final _events = StreamController<Map<String, Object?>>.broadcast();
  final calls = <String>[];
  var frames = 0;
  var frameBytes = 0;
  Map<String, Object?>? lastFrame;

  @override
  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) {
    calls.add(command);
    return inner.call(command, args);
  }

  @override
  Stream<Map<String, Object?>> get events => _events.stream;

  Future<void> close() => _sub.cancel();
}

WorkbenchController _c(WidgetTester tester) => (tester.state(
  find.byType(WorkbenchCanvas),
) as WorkbenchCanvasState).widget.controller;

Future<void> _wait(
  WidgetTester tester,
  bool Function() ok, {
  required String what,
  int seconds = 30,
}) async {
  for (var i = 0; i < seconds * 10; i++) {
    if (ok()) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  fail('timed out waiting for $what');
}

Future<void> _tap(WidgetTester tester, String key) async {
  await _wait(
    tester,
    () => find.byKey(ValueKey(key)).evaluate().isNotEmpty,
    what: key,
  );
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pump(const Duration(milliseconds: 300));
}

/// A circuit of 20 parts on the Uno: ten LEDs with their resistors, the
/// first five on the pins the lesson's program runs along.
Future<String> _bench(EngineClient engine, String name) async {
  Future<Map<String, Object?>> ok(String c, Map<String, Object?> a) async {
    final r = await engine.call(c, a);
    expect(r['ok'], isTrue, reason: '$c: $r');
    return r;
  }

  final r = await ok('sim.new', {'name': name, 'board': 'uno'});
  final id = '${(r['circuit'] as Map)['id']}';
  for (var i = 0; i < 10; i++) {
    await ok('sim.place', {'id': id, 'kind': 'led'});
    await ok('sim.place', {'id': id, 'kind': 'resistor'});
  }
  await ok('sim.program', {'id': id, 'lesson': 'uno-17'});
  for (var pin = 3; pin <= 7; pin++) {
    await ok('sim.wire', {
      'id': id,
      'from': 'board.D$pin',
      'to': 'r${pin - 2}.a',
    });
  }
  return id;
}

Future<void> _pump(
  WidgetTester tester,
  EngineClient engine,
  String id, {
  SimHostFactory? host,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        engineConnectionProvider.overrideWithValue(engine),
        if (host != null) workbenchSimHostProvider.overrideWithValue(host),
      ],
      child: MaterialApp(
        theme: omniTheme(),
        scaffoldMessengerKey: messengerKey,
        home: WorkbenchPage(id: id),
      ),
    ),
  );
  await _wait(
    tester,
    () =>
        find.byType(WorkbenchCanvas).evaluate().isNotEmpty &&
        _c(tester).ready &&
        _c(tester).sim != null,
    what: 'the bench opened',
  );
}

/// The frame timings and the frames that came, while the bench runs for
/// [seconds], as one PERF line.
Future<void> _measure(
  WidgetTester tester,
  String what,
  _Watched watched,
) async {
  final timings = <FrameTiming>[];
  void take(List<FrameTiming> t) => timings.addAll(t);
  // Warm up first, so the isolate start and the first layout are not
  // counted.
  await Future<void>.delayed(const Duration(seconds: 3));
  final frames0 = watched.frames, bytes0 = watched.frameBytes;
  final sim = _c(tester).sim!;
  final t0 = sim.timeNs;
  final clock = Stopwatch()..start();
  SchedulerBinding.instance.addTimingsCallback(take);
  await Future<void>.delayed(const Duration(seconds: 10));
  SchedulerBinding.instance.removeTimingsCallback(take);
  clock.stop();
  final seconds = clock.elapsedMilliseconds / 1000;
  final frames = watched.frames - frames0;
  final bytes = watched.frameBytes - bytes0;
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
    'PERF $what: ${(frames / seconds).toStringAsFixed(1)} session frames a '
    'second asked ${SessionCalls.screenFrames}, '
    '${frames == 0 ? 0 : bytes ~/ frames} bytes a frame, '
    'simulated ${((sim.timeNs - t0) / 1e9 / seconds).toStringAsFixed(2)} x '
    'real time; UI ${timings.length} frames, '
    'frame ${stats(timings.map((t) => t.totalSpan))}, '
    'build ${stats(timings.map((t) => t.buildDuration))}, '
    'raster ${stats(timings.map((t) => t.rasterDuration))}, '
    '${timings.isEmpty ? 0 : (100 * over / timings.length).toStringAsFixed(1)}% '
    'over 16.7 ms',
  );
  expect(frames / seconds, greaterThan(SessionCalls.screenFrames * 0.8));
  // What the service adds on the screen's isolate for each frame: the
  // message read back from its JSON text, as ServiceEngineClient does.
  final raw = LinkMessage.encode({
    't': LinkMessage.event,
    'event': watched.lastFrame,
  });
  final decode = Stopwatch()..start();
  for (var i = 0; i < 300; i++) {
    LinkMessage.decode(raw);
  }
  decode.stop();
  final perFrameUs = decode.elapsedMicroseconds / 300;
  debugPrint(
    'PERF $what decode: ${perFrameUs.toStringAsFixed(0)} us a frame on the '
    'screen\'s isolate, ${(perFrameUs * SessionCalls.screenFrames / 1000).toStringAsFixed(1)} '
    'ms a second at ${SessionCalls.screenFrames} frames',
  );
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late _Watched service;

  setUpAll(() async {
    FlutterForegroundTask.initCommunicationPort();
    final started = await connectToService(
      control: const ForegroundServiceControl(),
      link: ForegroundTaskLink.new,
    );
    expect(started.client, isA<ServiceEngineClient>());
    service = _Watched(started.client);
  });

  testWidgets('the workbench runs, pauses, steps and takes a press in a '
      'session in the service', (tester) async {
    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
    final made = await service.call('sim.new', {'lesson': 'uno-06'});
    final id = '${(made['circuit'] as Map)['id']}';
    await _pump(tester, service, id);
    final c = _c(tester);
    await _tap(tester, 'sim-run');
    await _wait(
      tester,
      () => c.sim!.running && c.sim!.timeNs > 0,
      what: 'the run',
    );
    final listed = await service.call(SessionCalls.list);
    final sessions = [
      for (final s in listed['sessions'] as List) (s as Map)['id'],
    ];
    expect(sessions, isNotEmpty, reason: 'the service lists the session');
    expect(c.sim!.parts['led1']!['on'], isFalse);
    c.sim!.control('btn', 'pressed', true);
    await _wait(
      tester,
      () => c.sim!.parts['led1']!['on'] == true,
      what: 'the LED to light on the press',
    );
    c.sim!.control('btn', 'pressed', false);
    await _wait(
      tester,
      () => c.sim!.parts['led1']!['on'] == false,
      what: 'the LED to go out on the release',
    );
    await _tap(tester, 'sim-run');
    await _wait(tester, () => !c.sim!.running, what: 'the pause');
    final paused = c.sim!.timeNs;
    await _tap(tester, 'sim-step');
    await _wait(tester, () => c.sim!.timeNs > paused, what: 'the step');
    expect(
      service.calls.where((n) => n.startsWith('session.')),
      containsAll([
        SessionCalls.open,
        SessionCalls.run,
        SessionCalls.input,
        SessionCalls.pause,
        SessionCalls.step,
      ]),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the frame cost of a 20-part bench, through the service and '
      'on an isolate in the app', (tester) async {
    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
    final id = await _bench(service, 'Frame cost');
    final inApp = _Watched(LocalSessions(runner: IsolateSessionRunner.new));
    // Each path twice, in turn, so a warm-up of the GPU or the JIT counts
    // against neither.
    for (final round in [1, 2]) {
      for (final (what, watched, host) in [
        ('service', service, null),
        ('app_isolate', inApp, (SimSource s) => SessionSimHost(inApp, s)),
      ]) {
        await _pump(tester, service, id, host: host);
        expect(_c(tester).doc!.parts.length, 20);
        await _tap(tester, 'sim-run');
        await _measure(tester, '${what}_20_parts_round_$round', watched);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      }
    }
    await inApp.close();
  });
}
