import 'dart:io';
import 'dart:ui' show PictureRecorder;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/simulator/breadboard_painter.dart';
import 'package:omniden_app/ui/simulator/circuit_view.dart';
import 'package:omniden_app/ui/simulator/schematic.dart';
import 'package:omniden_app/ui/simulator/sim_controller.dart';
import 'package:omniden_app/ui/simulator/sim_core.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/simulator/sim_labels.dart';
import 'package:omniden_app/ui/theme.dart';

/// A lesson circuit with a board, a breadboard and labelled parts.
const _circuit =
    '../../lessons/foundations/06-three-and-five-volts/circuit.yaml';

/// Every label the [kind] drawing painted at the system text size
/// [scale], with the drawing's own bounds.
Future<List<({String text, Rect at, Rect bounds})>> _labels(
  WidgetTester tester,
  CircuitViewKind kind,
  double scale,
) async {
  final c = SimController(
    SimSource(circuit: File(_circuit).readAsStringSync()),
    host: LocalSimHost.new,
  );
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: omniTheme(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 400,
            child: CircuitView(controller: c, kind: kind),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  final out = <({String text, Rect at, Rect bounds})>[];
  for (final e in find.byType(CustomPaint).evaluate()) {
    final labels = switch ((e.widget as CustomPaint).painter) {
      final BreadboardBackPainter p => p.labels,
      final BreadboardFrontPainter p => p.labels,
      final SchematicPainter p => p.labels,
      _ => null,
    };
    if (labels == null) continue;
    for (final l in labels.drawn) {
      out.add((text: l.text, at: l.at, bounds: labels.bounds));
    }
  }
  await tester.pumpWidget(const SizedBox());
  c.dispose();
  return out;
}

void main() {
  for (final kind in CircuitViewKind.values) {
    testWidgets('the ${kind.name}\'s labels follow the system text size, '
        'capped, and stay inside the drawing', (tester) async {
      final normal = await _labels(tester, kind, 1.0);
      final large = await _labels(tester, kind, 2.0);
      expect(normal, isNotEmpty);
      expect(large.map((l) => l.text), normal.map((l) => l.text));
      for (var i = 0; i < normal.length; i++) {
        final (n, l) = (normal[i], large[i]);
        // At 200 % the labels grow, by the cap, not the whole 2.0.
        expect(
          l.at.height / n.at.height,
          moreOrLessEquals(simLabelMaxScale, epsilon: 0.15),
          reason: n.text,
        );
        for (final label in [n, l]) {
          final inside = label.bounds.inflate(0.01);
          expect(
            inside.contains(label.at.topLeft) &&
                inside.contains(label.at.bottomRight),
            isTrue,
            reason: '${label.text} at ${label.at} in ${label.bounds}',
          );
        }
      }
    });
  }

  test('a label that would cross the drawing\'s edge is moved in', () {
    final labels = SimLabels(
      const TextScaler.linear(simLabelMaxScale),
      const Rect.fromLTWH(0, 0, 100, 50),
    );
    final canvas = Canvas(PictureRecorder());
    // Beside a pin at the right edge, and above the top.
    labels.paint(canvas, 'GND', const TextStyle(fontSize: 8), (_) {
      return const Offset(96, 20);
    });
    labels.paint(canvas, 'a', const TextStyle(fontSize: 8), (s) {
      return Offset(10, -s.height / 2);
    });
    for (final l in labels.drawn) {
      expect(l.at.right, lessThanOrEqualTo(100), reason: l.text);
      expect(l.at.top, greaterThanOrEqualTo(0), reason: l.text);
    }
    expect(labels.drawn.first.at.height, greaterThan(8));
  });
}
