import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/simulator/breadboard_layout.dart';
import 'package:omniden_app/ui/simulator/circuit_view.dart';
import 'package:omniden_app/ui/simulator/sim_controller.dart';
import 'package:omniden_app/ui/simulator/sim_core.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/theme.dart';

/// Every circuit the app draws from a file: each lesson's and exercise's,
/// and each sample's.
List<File> _circuits() => [
  for (final dir in ['../../lessons', 'assets/samples'])
    ...Directory(dir)
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('circuit.yaml')),
]..sort((a, b) => a.path.compareTo(b.path));

/// Two segments of different nets lying on one line and overlapping, so
/// one wire hides the other.
bool _overlap((Offset, Offset) s, (Offset, Offset) t) {
  final (a, b) = s;
  final (c, d) = t;
  bool flat(Offset p, Offset q) => (p.dy - q.dy).abs() < 0.01;
  bool upright(Offset p, Offset q) => (p.dx - q.dx).abs() < 0.01;
  double lo(double x, double y) => x < y ? x : y;
  double hi(double x, double y) => x > y ? x : y;
  if (flat(a, b) && flat(c, d) && (a.dy - c.dy).abs() < 0.01) {
    return hi(lo(a.dx, b.dx), lo(c.dx, d.dx)) + 1 <
        lo(hi(a.dx, b.dx), hi(c.dx, d.dx));
  }
  if (upright(a, b) && upright(c, d) && (a.dx - c.dx).abs() < 0.01) {
    return hi(lo(a.dy, b.dy), lo(c.dy, d.dy)) + 1 <
        lo(hi(a.dy, b.dy), hi(c.dy, d.dy));
  }
  return false;
}

void main() {
  test('every wire in every lesson and sample drawing runs in straight '
      'lines with square bends, and no wire runs over another net\'s', () {
    final files = _circuits();
    expect(files.length, greaterThan(50));
    final slanted = <String>[];
    final hidden = <String>[];
    var drawn = 0;
    for (final f in files) {
      final c = SimController(
        SimSource(circuit: f.readAsStringSync()),
        host: LocalSimHost.new,
      );
      if (!c.load.ok) {
        c.dispose();
        continue;
      }
      final l = BreadboardLayout.of(c.circuit, c.wiring);
      final segments = <(int, (Offset, Offset))>[];
      for (final w in l.wires) {
        drawn++;
        for (var i = 1; i < w.points.length; i++) {
          final a = w.points[i - 1], b = w.points[i];
          if ((a.dx - b.dx).abs() > 0.01 && (a.dy - b.dy).abs() > 0.01) {
            slanted.add('${f.path} ${w.color ?? w.net}');
            break;
          }
          if (w.net >= 0) segments.add((w.net, (a, b)));
        }
      }
      for (var i = 0; i < segments.length; i++) {
        for (var j = i + 1; j < segments.length; j++) {
          if (segments[i].$1 != segments[j].$1 &&
              _overlap(segments[i].$2, segments[j].$2)) {
            hidden.add('${f.path} nets ${segments[i].$1}/${segments[j].$1}');
          }
        }
      }
      c.dispose();
    }
    expect(drawn, greaterThan(200));
    expect(slanted, isEmpty);
    expect(hidden, isEmpty);
  });

  test('foundations-06\'s ground wire leaves the Uno\'s GND pin '
      'sideways and bends on the grid, not across the board', () {
    final text = File(
      '../../lessons/foundations/06-three-and-five-volts/circuit.yaml',
    ).readAsStringSync();
    final c = SimController(SimSource(circuit: text), host: LocalSimHost.new);
    final l = BreadboardLayout.of(c.circuit, c.wiring);
    final ground = l.wires.firstWhere((w) => w.color == 'black');
    final pts = ground.points;
    expect(pts.length, greaterThan(2));
    // Off the board before it turns, never over the board's face.
    final face = l.boardRect.deflate(4);
    for (var i = 1; i < pts.length; i++) {
      final mid = (pts[i - 1] + pts[i]) / 2;
      expect(face.contains(mid), isFalse, reason: 'segment $i over the board');
    }
    // Each bend is on a line of the hole grid or between two lines.
    for (final p in pts.skip(1).take(pts.length - 2)) {
      final (gx, gy) = l.gridAt(p);
      expect((gx * 2 - (gx * 2).round()).abs(), lessThan(0.01));
      expect((gy * 2 - (gy * 2).round()).abs(), lessThan(0.01));
    }
    c.dispose();
  });

  Future<double> drawnScale(
    WidgetTester tester,
    Size screen,
    double width, {
    double maxHeight = 0.4,
  }) async {
    final text = File(
      '../../lessons/foundations/06-three-and-five-volts/circuit.yaml',
    ).readAsStringSync();
    final c = SimController(SimSource(circuit: text), host: LocalSimHost.new);
    final natural = BreadboardLayout.of(c.circuit, c.wiring).size;
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: omniTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: CircuitView(controller: c, maxHeight: maxHeight),
            ),
          ),
        ),
      ),
    );
    final box = tester.getSize(find.byKey(const ValueKey('sim-breadboard')));
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    return box.width / natural.width;
  }

  testWidgets('on a tablet the breadboard takes the width it has, up to a '
      'cap, and a short screen does not shrink its holes below their size', (
    tester,
  ) async {
    // A tablet on its side: the height cap alone would draw it at 0.65.
    expect(
      await drawnScale(tester, const Size(1280, 800), 700),
      closeTo(1.0, 0.02),
    );
    // Upright with room below, as a lesson's Wire section has, the width
    // wins, up to the cap.
    expect(
      await drawnScale(tester, const Size(800, 1280), 700, maxHeight: 0.6),
      greaterThan(1.2),
    );
    expect(
      await drawnScale(tester, const Size(1600, 2400), 1400, maxHeight: 0.6),
      closeTo(1.4, 0.01),
    );
    // A phone stays as wide as the phone.
    expect(await drawnScale(tester, const Size(360, 780), 320), lessThan(0.6));
  });
}
