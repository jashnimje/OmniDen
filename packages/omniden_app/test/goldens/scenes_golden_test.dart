import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/learn/illustrations/lesson_scene.dart';
import 'package:omniden_engine/omniden_engine.dart';

import '../fake_engine.dart';
import '../learn/scene_runs.dart';
import 'golden_harness.dart';

/// The lesson scenes of lessons/FORMAT.md (Scenes), each drawn as a lesson
/// places it, in its still (the reduced-motion drawing, which is also
/// where an animated scene rests), in both themes on a phone. A few cover
/// each group: a circuit idea, a waveform, a protocol, a timeline, the
/// breadboard and a pinout.
const _scenes = {
  'divider': '### Scene: divider (r1: 10k, r2: 4k7)',
  'led-resistor': '### Scene: led-resistor (ohms: 220, color: green)',
  'serial': '### Scene: serial (byte: A, baud: 9600)',
  'i2c': '### Scene: i2c (address: 0x27, rw: write)',
  'mqtt': '### Scene: mqtt (topic: den/temp, payload: 21.5)',
  'deep-sleep': '### Scene: deep-sleep (awake_ms: 500, sleep_s: 60)',
  'breadboard': '### Scene: breadboard (size: full, rails: split, hole: w5)',
  'pinout': '### Scene: pinout (pins: IO23 IO25)',
};

/// The scenes added for the skipped ideas, each on the board its lesson
/// uses, in both themes too.
const _more = {
  'resistor-bands': ('### Scene: resistor-bands (ohms: 4k7)', 'uno'),
  'meter': ('### Scene: meter (measure: amps)', 'uno'),
  'build-order': ('### Scene: build-order (step: 3)', 'uno'),
  'mains-safety': ('### Scene: mains-safety', 'uno'),
  'memory-map': ('### Scene: memory-map (globals: 192)', 'uno'),
  'memory-map-esp32': ('### Scene: memory-map (scale: to-scale)', 'esp32'),
  'psram-map': ('### Scene: psram-map (buffer: 153600)', 'esp32s3'),
  'supply-budget': (
    '### Scene: supply-budget (loads: Uno=50 servo=250, count: 2)',
    'uno',
  ),
  'input-thresholds': ('### Scene: input-thresholds (volts: 2.2)', 'uno'),
  'touch': ('### Scene: touch', 'esp32'),
  'dac': ('### Scene: dac (shape: sine)', 'esp32'),
  'rssi': ('### Scene: rssi (at_m: 2, metres: 10)', 'esp32'),
  'nvs': ('### Scene: nvs (writes: 900)', 'esp32'),
  'ota': ('### Scene: ota (step: 4)', 'esp32'),
};

/// Every scene kind with its defaults, for a look at the lot with
/// `SCENE_PREVIEW=1 flutter test --update-goldens`; not compared.
final _preview = Platform.environment['SCENE_PREVIEW'] == '1';

Widget _scene(
  String line, {
  String board = 'uno',
  String lesson = 'uno-02',
  String? circuit,
}) => MediaQuery(
  data: const MediaQueryData(disableAnimations: true),
  child: LessonSceneScope(
    lesson: lesson,
    board: board,
    circuit: circuit ?? 'format: 1\nboard: $board\n',
    child: Builder(
      builder: (context) => Scaffold(
        backgroundColor: OmniPalette.of(context).background,
        body: SingleChildScrollView(
          padding: OmniInset.card,
          child: LessonSceneView(line: line),
        ),
      ),
    ),
  ),
);

void main() {
  setUpGoldens();

  for (final MapEntry(key: name, value: line) in _scenes.entries) {
    for (final b in Brightness.values) {
      testWidgets('scene $name, ${b.name}', (tester) async {
        await pumpGoldenScreen(
          tester,
          FakeEngine(),
          _scene(line, board: name == 'pinout' ? 'esp32' : 'uno'),
          brightness: b,
          pushed: false,
        );
        await expectGolden('${b.name}/scene-$name');
      });
    }
  }

  for (final MapEntry(key: name, value: (line, board)) in _more.entries) {
    for (final b in Brightness.values) {
      testWidgets('scene $name, ${b.name}', (tester) async {
        await pumpGoldenScreen(
          tester,
          FakeEngine(),
          _scene(line, board: board),
          brightness: b,
          pushed: false,
        );
        await expectGolden('${b.name}/scene-$name');
      });
    }
  }

  for (final MapEntry(key: name, value: run) in sceneRuns.entries) {
    for (final b in Brightness.values) {
      testWidgets('scene $name from the lesson\'s run, ${b.name}', (
        tester,
      ) async {
        final engine = run.answer(FakeEngine());
        await pumpGoldenScreen(
          tester,
          engine,
          _scene(
            run.line,
            board: run.l.board,
            lesson: run.lesson,
            circuit: run.l.circuit,
          ),
          brightness: b,
          pushed: false,
        );
        await expectGolden('${b.name}/scene-$name');
      });
    }
  }

  if (_preview) {
    for (final kind in lessonSceneKinds.keys) {
      if (kind == 'timing') continue;
      testWidgets('preview $kind', (tester) async {
        final esp = const {'wifi-join', 'cores', 'deep-sleep', 'pinout'};
        await pumpGoldenScreen(
          tester,
          FakeEngine(),
          _scene(
            '### Scene: $kind',
            board: esp.contains(kind) ? 'esp32' : 'uno',
          ),
          brightness: Brightness.light,
          pushed: false,
        );
        await expectGolden('preview/scene-$kind');
      });
    }
  }
}
