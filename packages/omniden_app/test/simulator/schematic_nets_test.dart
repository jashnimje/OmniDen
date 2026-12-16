import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/simulator/schematic.dart';
import 'package:omniden_app/ui/simulator/sim_controller.dart';
import 'package:omniden_app/ui/simulator/sim_core.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';

bool _on(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len = ab.distanceSquared;
  if (len == 0) return (p - a).distance < 0.5;
  final t = ((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len;
  if (t < -0.001 || t > 1.001) return false;
  return (p - (a + ab * t)).distance < 0.5;
}

/// The pins of each net the schematic draws that no line joins to the
/// rest of that net, as "net: pins". Supply and ground nets are drawn with
/// symbols, not lines, so they are left out.
List<String> _unjoined(SchematicLayout l, SimController c) {
  final out = <String>[];
  final pins = <int, List<(String, Offset)>>{};
  for (final p in l.parts) {
    for (final MapEntry(key: name, value: at) in p.pins.entries) {
      final net = c.wiring.netOf(p.id, name);
      if (net.rail != null) continue;
      pins.putIfAbsent(net.index, () => []).add(('${p.id}.$name', at));
    }
  }
  for (final MapEntry(key: gpio, value: at) in l.boardPins.entries) {
    final net = c.wiring.pins[gpio]!.net;
    if (net.rail != null) continue;
    pins.putIfAbsent(net.index, () => []).add(('board gpio $gpio', at));
  }
  for (final MapEntry(key: net, value: list) in pins.entries) {
    if (list.length < 2) continue;
    final wires = [
      for (final w in l.wires)
        if (w.net == net) w,
    ];
    // Grow the joined set from the first pin along every line touching it.
    final joined = {0};
    var grew = true;
    while (grew) {
      grew = false;
      for (final w in wires) {
        bool touches(Offset p) => [
          for (var i = 1; i < w.points.length; i++)
            _on(p, w.points[i - 1], w.points[i]),
        ].any((x) => x);
        final hit = [for (final i in joined) touches(list[i].$2)].any((x) => x);
        if (!hit) continue;
        for (var i = 0; i < list.length; i++) {
          if (!joined.contains(i) && touches(list[i].$2)) {
            joined.add(i);
            grew = true;
          }
        }
      }
      // Two pins on one spot (a part's pin on another's) are joined.
      for (var i = 0; i < list.length; i++) {
        if (joined.contains(i)) continue;
        if (joined.any((j) => (list[j].$2 - list[i].$2).distance < 0.5)) {
          joined.add(i);
          grew = true;
        }
      }
    }
    final left = [
      for (var i = 0; i < list.length; i++)
        if (!joined.contains(i)) list[i].$1,
    ];
    if (left.isNotEmpty) out.add('net $net: ${left.join(', ')}');
  }
  return out;
}

void main() {
  test('in every lesson and sample schematic, each pin is joined by a line '
      'to the rest of its net, a board pin in the middle of a divider too', () {
    final files = [
      for (final dir in ['../../lessons', 'assets/samples'])
        ...Directory(dir)
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('circuit.yaml')),
    ]..sort((a, b) => a.path.compareTo(b.path));
    final broken = <String>[];
    for (final f in files) {
      final c = SimController(
        SimSource(circuit: f.readAsStringSync()),
        host: LocalSimHost.new,
      );
      if (c.load.ok) {
        final l = SchematicLayout.of(c.circuit, c.wiring);
        for (final u in _unjoined(l, c)) {
          broken.add('${f.path}: $u');
        }
      }
      c.dispose();
    }
    expect(broken, isEmpty);
  });
}
