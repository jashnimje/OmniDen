import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/canvas/part_colors.dart';
import 'package:omniden_app/ui/design/canvas/sim_colors.dart';
import 'package:omniden_app/ui/design/tokens.dart';
import 'package:omniden_app/ui/simulator/breadboard_layout.dart';
import 'package:omniden_app/ui/simulator/part_art.dart';
import 'package:omniden_sim/omniden_sim.dart';

/// The parts added for the later Uno and the ESP32 lessons are drawn from
/// their live state: the OLED's pixels, the strip's colours, the PIR's lit
/// dome, and a plain module for the rest.
void main() {
  const circuit = '''
format: 1
board: uno
parts:
  - {id: oled, kind: ssd1306}
  - {id: strip, kind: led_strip, props: {count: 3}}
  - {id: pir, kind: pir, props: {warmup_s: 0}}
  - {id: bt, kind: hc05}
  - {id: q, kind: npn_transistor}
  - {id: sr, kind: shift_register_74hc595}
nets:
  - [board.5V, oled.vcc, strip.vcc, pir.vcc, bt.vcc]
  - [board.GND, oled.gnd, strip.gnd, pir.gnd, bt.gnd]
  - [board.A4, oled.sda]
  - [board.A5, oled.scl]
  - [board.D6, strip.din]
  - [board.D2, pir.out]
''';

  Future<ui.Image> paint(PartPlace place, Map<String, Object?> state) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    paintPart(
      canvas,
      place,
      state,
      SimColors.from(OmniPalette.teal),
      text: const TextStyle(fontSize: 8),
    );
    final r = place.body.inflate(4);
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

  testWidgets('each new part paints from its state', (tester) async {
    await tester.runAsync(() async {
      final sim = Simulation.load(circuit);
      final layout = BreadboardLayout.of(sim.circuit, sim.wiring);
      PartPlace place(String id) =>
          layout.parts.firstWhere((p) => p.spec.id == id);

      // The OLED: light its whole RAM and the panel fills with lit pixels.
      final oled = sim.part<Ssd1306Model>('oled');
      final bus = sim.wiring.i2c..start(0x3c, read: false);
      for (final b in [0x00, 0xaf, 0xa1, 0xc8, 0x20, 0x00]) {
        bus.write(b);
      }
      bus.stop();
      bus.start(0x3c, read: false);
      bus.write(0x40);
      for (var i = 0; i < 1024; i++) {
        bus.write(0xff);
      }
      bus.stop();
      expect(oled.litPixels, 128 * 64);
      final lit = await paint(place('oled'), oled.state);
      // Lit pixels, blended at their edges, far brighter than the glass.
      final c = await colourAt(lit, place('oled').body.center);
      expect(c.g, greaterThan(0.4));
      expect(c.b, greaterThan(0.5));
      // Off, the glass stays dark.
      final dark = await paint(place('oled'), {...oled.state, 'on': false});
      expect(
        await colourAt(dark, place('oled').body.center),
        PartColors.oledGlass,
      );

      final strip = sim.part<LedStripModel>('strip')
        ..receive([0, 255, 0, 0, 0, 0, 0, 0, 255]);
      expect(strip.state['colors'], ['#ff0000', '#000000', '#0000ff']);
      await paint(place('strip'), strip.state);

      sim.control('pir', 'motion', true);
      await paint(place('pir'), sim.partState('pir'));
      for (final id in ['bt', 'q', 'sr']) {
        await paint(place(id), sim.partState(id));
      }
      await sim.dispose();
    });
  });
}
