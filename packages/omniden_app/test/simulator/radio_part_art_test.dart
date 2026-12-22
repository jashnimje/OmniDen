import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/canvas/part_colors.dart';
import 'package:omniden_app/ui/design/canvas/sim_colors.dart';
import 'package:omniden_app/ui/design/tokens.dart';
import 'package:omniden_app/ui/simulator/breadboard_layout.dart';
import 'package:omniden_app/ui/simulator/part_art.dart';
import 'package:omniden_sim/omniden_sim.dart';

/// The IR, 433 MHz, RFID and radar parts each have their own drawing,
/// which follows their state: the IR LED glows, the socket's light comes
/// on, the reader lights when a card is on it.
void main() {
  const circuit = '''
format: 1
board: uno
parts:
  - {id: ir, kind: ir_led}
  - {id: rx, kind: ir_receiver}
  - {id: remote, kind: ir_remote}
  - {id: tx433, kind: rf433_transmitter}
  - {id: rx433, kind: rf433_receiver}
  - {id: socket, kind: rf433_socket}
  - {id: reader, kind: rc522}
  - {id: card, kind: rfid_card}
  - {id: radar, kind: ld2410}
  - {id: shifter, kind: level_shifter}
nets:
  - [board.D3, ir.anode]
  - [ir.cathode, board.GND]
''';

  Future<ui.Image> paint(PartPlace place, Map<String, Object?> state) async {
    final recorder = ui.PictureRecorder();
    paintPart(
      Canvas(recorder),
      place,
      state,
      SimColors.from(OmniPalette.teal),
      text: const TextStyle(fontSize: 8),
    );
    final r = place.body.inflate(8);
    return recorder.endRecording().toImage(
      r.right.ceil() + 1,
      r.bottom.ceil() + 1,
    );
  }

  Future<Color> colourAt(ui.Image image, Offset at) async {
    final bytes = (await image.toByteData())!;
    final i = (at.dy.floor() * image.width + at.dx.floor()) * 4;
    return Color.fromARGB(
      bytes.getUint8(i + 3),
      bytes.getUint8(i),
      bytes.getUint8(i + 1),
      bytes.getUint8(i + 2),
    );
  }

  Future<bool> same(
    PartPlace p,
    Map<String, Object?> a,
    Map<String, Object?> b,
  ) async {
    final x = await (await paint(p, a)).toByteData();
    final y = await (await paint(p, b)).toByteData();
    return x!.buffer.asUint8List().toString() ==
        y!.buffer.asUint8List().toString();
  }

  testWidgets('each radio part has its own drawing that follows its state', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final sim = Simulation.load(circuit);
      final layout = BreadboardLayout.of(sim.circuit, sim.wiring);
      PartPlace place(String id) =>
          layout.parts.firstWhere((p) => p.spec.id == id);

      final ir = place('ir');
      expect(
        await colourAt(await paint(ir, {'lit': true}), ir.body.center),
        PartColors.irGlow,
      );
      expect(
        await colourAt(await paint(ir, {'lit': false}), ir.body.center),
        PartColors.irLens,
      );

      for (final (id, off, on) in [
        (
          'rx',
          {'receiving': false},
          {'receiving': true, 'last_code': 'NEC address 0x0 command 0x45'},
        ),
        ('remote', {'held': null}, {'held': 'play'}),
        ('tx433', {'sending': false}, {'sending': true}),
        ('rx433', {'data': false}, {'data': true}),
        ('socket', {'on': false}, {'on': true}),
        ('reader', {'card': null}, {'card': 'DE AD BE EF'}),
        ('card', {'tapped': false}, {'tapped': true}),
        ('radar', {'out': false}, {'out': true}),
        ('shifter', {'ch1': 'high'}, {'ch1': 'low'}),
      ]) {
        expect(await same(place(id), off, on), isFalse, reason: id);
      }

      // None of them falls back to the plain named module.
      expect(
        await colourAt(
          await paint(place('radar'), {}),
          place('radar').body.topLeft + const Offset(1, 1),
        ),
        isNot(PartColors.module),
      );
      await sim.dispose();
    });
  });
}
