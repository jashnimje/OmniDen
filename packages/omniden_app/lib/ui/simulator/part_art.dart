/// Each part drawn in the breadboard view from its live state: LEDs glow
/// by their current, the LCD shows its characters, the servo arm turns.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import 'breadboard_layout.dart';
import '../design/canvas/part_colors.dart';
import '../design/canvas/sim_colors.dart';

/// Draws [part] as it is now, from [state].
void paintPart(
  Canvas canvas,
  PartPlace part,
  Map<String, Object?> state,
  SimColors colors, {
  required TextStyle text,
}) {
  final legs = Paint()
    ..color = PartColors.lead
    ..strokeWidth = 1.6
    ..strokeCap = StrokeCap.round;
  final body = part.body;
  final twoLegs = part.pins.length == 2 && !_moduleKinds.contains(part.kind.id);
  for (final MapEntry(key: name, value: p) in part.pins.entries) {
    final seated = part.seated[name] ?? part.onBreadboard;
    final end = twoLegs ? _legEnd(part, body, p) : _nearestOn(body, p);
    if (seated) {
      // The lead goes down into its hole: a dark mouth with the metal in it.
      canvas.drawCircle(p, 3.1, Paint()..color = PartColors.holeMouth);
    }
    canvas.drawLine(p, end, legs..strokeWidth = twoLegs ? 1.6 : 3);
    if (seated) {
      canvas.drawCircle(p, 1.5, Paint()..color = PartColors.leadTip);
    } else if (!twoLegs) {
      // A part on wires has header pins along its side.
      canvas.drawCircle(p, 2.5, Paint()..color = SimColors.header);
    } else {
      canvas.drawCircle(p, 1.6, Paint()..color = PartColors.lead);
    }
  }
  switch (part.kind.id) {
    case 'resistor':
      _resistor(canvas, part, _num(part.spec.props['ohms'], 220));
    case 'led':
      _led(canvas, part, state);
    case 'rgb_led':
      _dome(canvas, body.center, _hex(state['color']), _bright(state));
    case 'button':
      _button(canvas, body, state['pressed'] == true);
    case 'knob':
      _knob(canvas, body, _num(state['position'], 0.5));
    case 'light_sensor':
      _lightSensor(canvas, body, _num(state['lux'], 300));
    case 'buzzer':
      _buzzer(canvas, body, state, text);
    case 'servo':
      _servo(canvas, body, state, text);
    case 'lcd1602_i2c':
      _lcd(canvas, body, state, text);
    case 'dht22':
      _dht(canvas, body, state, text);
    case 'hcsr04':
      _sonar(canvas, body, state, text);
    case 'diode':
      _diode(canvas, part);
    case 'capacitor':
      _capacitor(canvas, body);
    case 'motor':
      _motor(canvas, body, state);
    case 'ssd1306':
      _oled(canvas, body, state);
    case 'led_strip':
      _strip(canvas, body, state);
    case 'pir':
      _pir(canvas, body, state);
    case 'ir_led':
      _irLed(canvas, body, state['lit'] == true);
    case 'ir_receiver':
      _irReceiver(canvas, body, state, text);
    case 'ir_remote':
      _irRemote(canvas, body, state);
    case 'rf433_transmitter':
      _rfModule(canvas, body, state['sending'] == true);
    case 'rf433_receiver':
      _rfModule(canvas, body, state['data'] == true);
    case 'rf433_socket':
      _socket(canvas, body, state['on'] == true);
    case 'rc522':
      _reader(canvas, body, state['card'] != null);
    case 'rfid_card':
      _card(canvas, body, state['tapped'] == true);
    case 'ld2410':
      _radar(canvas, body, state['out'] == true);
    case 'level_shifter':
      _shifter(canvas, body, state);
    default:
      _module(canvas, body, part.kind.shortName, text);
  }
}

double _num(Object? v, double fallback) => v is num ? v.toDouble() : fallback;

double _bright(Map<String, Object?> s) {
  final r = _num(s['r'], 0), g = _num(s['g'], 0), b = _num(s['b'], 0);
  return max(r, max(g, b));
}

Color _hex(Object? v) => PartColors.hex(v);

Offset _nearestOn(Rect r, Offset p) =>
    Offset(p.dx.clamp(r.left, r.right), p.dy.clamp(r.top, r.bottom));

/// The corner of a sensor's or module's own board.
const _boardCorner = Radius.circular(3);

/// Parts drawn as a module with a header, whatever their pin count.
const _moduleKinds = {'motor'};

/// Where a two-leg part's leg meets its body: a resistor's or a diode's at
/// the end of its body along the leads, the others at the body's edge
/// nearest the hole, so the leg rises from the hole to the body.
Offset _legEnd(PartPlace part, Rect body, Offset hole) {
  if (part.kind.id == 'resistor' || part.kind.id == 'diode') {
    final pins = part.pins.values.toList();
    final mid = (pins.first + pins.last) / 2;
    final d = hole - mid;
    final len = d.distance;
    if (len == 0) return mid;
    final half = min(len - 5, part.kind.id == 'diode' ? 13.0 : 15.0);
    return mid + d / len * max(half, 0);
  }
  final c = body.center;
  final toward = hole - c;
  final r = min(body.width, body.height) / 2 - 1;
  final len = toward.distance;
  if (len == 0) return c;
  return c + toward / len * min(r, len);
}

void _label(Canvas canvas, String s, Offset centre, TextStyle style) {
  final tp = TextPainter(
    text: TextSpan(text: s, style: style),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
  )..layout();
  tp.paint(canvas, centre - Offset(tp.width / 2, tp.height / 2));
}

/// The four colour bands of a resistor: two digits, the multiplier and
/// gold for 5 %.
List<Color> resistorBands(double ohms) {
  const digits = PartColors.bands;
  const gold = PartColors.gold;
  if (ohms < 10) return [digits[0], digits[0], gold, gold];
  var exp = (log(ohms) / ln10).floor() - 1;
  var lead = (ohms / pow(10, exp)).round();
  if (lead >= 100) {
    lead ~/= 10;
    exp++;
  }
  return [digits[lead ~/ 10], digits[lead % 10], digits[exp.clamp(0, 9)], gold];
}

void _resistor(Canvas canvas, PartPlace p, double ohms) {
  final pins = p.pins.values.toList();
  final a = pins.first, b = pins.last;
  final mid = (a + b) / 2;
  final len = min((b - a).distance - 10, 30.0);
  canvas.save();
  canvas.translate(mid.dx, mid.dy);
  canvas.rotate(p.angle);
  final body = Rect.fromCenter(center: Offset.zero, width: len, height: 9);
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, const Radius.circular(4.5)),
    Paint()..color = PartColors.resistor,
  );
  final bands = resistorBands(ohms);
  for (final (i, c) in bands.indexed) {
    final x = -len / 2 + len * (0.22 + i * 0.17 + (i == 3 ? 0.08 : 0));
    canvas.drawRect(Rect.fromLTWH(x - 1.4, -4.5, 2.8, 9), Paint()..color = c);
  }
  canvas.restore();
}

void _diode(Canvas canvas, PartPlace p) {
  final pins = p.pins.values.toList();
  final a = pins.first, b = pins.last;
  final mid = (a + b) / 2;
  final len = min((b - a).distance - 10, 26.0);
  canvas.save();
  canvas.translate(mid.dx, mid.dy);
  canvas.rotate(p.angle);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: len, height: 8),
      const Radius.circular(2),
    ),
    Paint()..color = PartColors.diode,
  );
  // The band marks the cathode, the end the current leaves by.
  canvas.drawRect(
    Rect.fromLTWH(len / 2 - 6, -4, 3, 8),
    Paint()..color = PartColors.diodeBand,
  );
  canvas.restore();
}

/// A ceramic disc capacitor: an orange disc between its legs.
void _capacitor(Canvas canvas, Rect body) {
  final r = min(body.width, body.height) / 2 + 2;
  canvas.drawCircle(body.center, r, Paint()..color = PartColors.capacitor);
  canvas.drawCircle(
    body.center - Offset(r * 0.3, r * 0.3),
    r * 0.25,
    Paint()..color = PartColors.domeShine,
  );
}

void _led(Canvas canvas, PartPlace p, Map<String, Object?> s) {
  final light = SimColors.ledLight('${s['color'] ?? p.spec.props['color']}');
  _dome(canvas, p.body.center, light, _num(s['brightness'], 0));
  // The long leg, the anode, is marked +, as the flat side marks the
  // cathode on the part itself.
  final anode = p.pins['anode'], cathode = p.pins['cathode'];
  if (anode != null && cathode != null && anode != cathode) {
    final away = (anode - cathode) / (anode - cathode).distance;
    final c = anode + away * 4.5;
    final plus = Paint()
      ..color = SimColors.plus
      ..strokeWidth = 1.2;
    canvas.drawLine(c - const Offset(2, 0), c + const Offset(2, 0), plus);
    canvas.drawLine(c - const Offset(0, 2), c + const Offset(0, 2), plus);
  }
  if (s['overdriven'] == true) {
    // A burned LED goes dark grey with a crack.
    final c = p.body.center;
    canvas.drawLine(
      c + const Offset(-4, -4),
      c + const Offset(3, 4),
      Paint()
        ..color = PartColors.burnt
        ..strokeWidth = 1.5,
    );
  }
}

void _dome(Canvas canvas, Offset c, Color light, double brightness) {
  final b = brightness.clamp(0.0, 1.0);
  if (b > 0.02) {
    canvas.drawCircle(
      c,
      8 + 14 * b,
      Paint()
        ..shader = RadialGradient(
          colors: [
            light.withValues(alpha: 0.75 * b),
            light.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: 8 + 14 * b)),
    );
  }
  final off = Color.lerp(light, PartColors.unlit, 0.55)!;
  canvas.drawCircle(c, 7, Paint()..color = Color.lerp(off, light, b)!);
  canvas.drawCircle(
    c + const Offset(-2.2, -2.2),
    2,
    Paint()..color = PartColors.domeShine,
  );
  canvas.drawCircle(
    c,
    7,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = PartColors.domeRim,
  );
}

void _button(Canvas canvas, Rect body, bool pressed) {
  final r = Rect.fromCenter(center: body.center, width: 24, height: 24);
  canvas.drawRRect(
    RRect.fromRectAndRadius(r, _boardCorner),
    Paint()..color = PartColors.buttonBase,
  );
  canvas.drawCircle(
    body.center,
    pressed ? 6.5 : 8,
    Paint()..color = pressed ? PartColors.buttonPressed : PartColors.buttonCap,
  );
}

void _knob(Canvas canvas, Rect body, double position) {
  final c = body.center;
  canvas.drawCircle(c, 17, Paint()..color = PartColors.knob);
  canvas.drawCircle(c, 11, Paint()..color = PartColors.knobFace);
  final a = (-225 + 270 * position.clamp(0.0, 1.0)) * pi / 180;
  canvas.drawLine(
    c,
    c + Offset(cos(a), sin(a)) * 10,
    Paint()
      ..color = PartColors.knobPointer
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round,
  );
}

void _lightSensor(Canvas canvas, Rect body, double lux) {
  final c = body.center;
  final level = (log(max(lux, 1)) / log(100000)).clamp(0.0, 1.0);
  canvas.drawCircle(
    c,
    10 + 8 * level,
    Paint()..color = PartColors.daylight.withValues(alpha: 0.35 * level),
  );
  canvas.drawCircle(c, 7, Paint()..color = PartColors.lightSensor);
  final path = Path()..moveTo(c.dx - 4, c.dy - 4);
  for (var i = 0; i < 4; i++) {
    path.lineTo(c.dx + (i.isEven ? 4 : -4), c.dy - 2 + i * 2);
  }
  canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..color = PartColors.lightSensorTrace
      ..strokeWidth = 1.2,
  );
}

void _buzzer(Canvas canvas, Rect body, Map<String, Object?> s, TextStyle t) {
  final c = body.center;
  canvas.drawCircle(c, 13, Paint()..color = PartColors.buzzer);
  canvas.drawCircle(c, 3, Paint()..color = PartColors.buzzerHole);
  final sounding = s['sounding'] == true;
  if (sounding) {
    final wave = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = PartColors.buzzerWave;
    for (var i = 0; i < 3; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: 17.0 + i * 5),
        -0.7,
        1.4,
        false,
        wave,
      );
    }
    final hz = _num(s['frequency_hz'], 0);
    _label(canvas, '${hz.round()} Hz', c + const Offset(0, -24), t);
  }
}

void _servo(Canvas canvas, Rect body, Map<String, Object?> s, TextStyle t) {
  final case_ = Rect.fromLTWH(body.left, body.top + 8, body.width * 0.72, 40);
  canvas.drawRRect(
    RRect.fromRectAndRadius(case_, const Radius.circular(4)),
    Paint()..color = PartColors.servo,
  );
  final pivot = Offset(case_.right - 16, case_.center.dy);
  canvas.drawCircle(pivot, 9, Paint()..color = PartColors.servoHub);
  final angle = _num(s['angle'], 90).clamp(0, 180);
  final a = -pi + angle * pi / 180;
  final tip = pivot + Offset(cos(a), sin(a)) * 30;
  canvas.drawLine(
    pivot,
    tip,
    Paint()
      ..color = PartColors.servoArm
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round,
  );
  canvas.drawCircle(pivot, 3, Paint()..color = PartColors.servoPin);
  // Short and left of the hub, so the arm never covers the reading.
  _label(
    canvas,
    '${angle.round()}\u00b0',
    Offset(case_.left + 18, case_.center.dy),
    t.copyWith(color: PartColors.onPart),
  );
}

void _lcd(Canvas canvas, Rect body, Map<String, Object?> s, TextStyle t) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, const Radius.circular(4)),
    Paint()..color = PartColors.lcdBoard,
  );
  final lines = (s['lines'] as List? ?? const []).map((l) => '$l').toList();
  final rows = max(1, lines.length);
  final cols = lines.isEmpty ? 16 : lines.map((l) => l.length).fold(16, max);
  final screen = body.deflate(12);
  final on = s['display_on'] != false && s['powered'] != false;
  final lit = s['backlight'] == true;
  canvas.drawRRect(
    RRect.fromRectAndRadius(screen, const Radius.circular(2)),
    Paint()..color = lit ? PartColors.lcdLit : PartColors.lcdDark,
  );
  final cellW = screen.width / cols;
  final cellH = screen.height / rows;
  final custom = (s['custom_chars'] as List? ?? const []);
  final ink = Paint()..color = lit ? PartColors.lcdInkLit : PartColors.lcdInk;
  final faint = Paint()
    ..color = (lit ? PartColors.lcdCellLit : PartColors.lcdCell);
  final dotW = cellW * 0.8 / 5;
  final dotH = cellH * 0.8 / 8;
  for (var r = 0; r < rows; r++) {
    final line = r < lines.length ? lines[r] : '';
    for (var c = 0; c < cols; c++) {
      final origin = Offset(
        screen.left + c * cellW + cellW * 0.1,
        screen.top + r * cellH + cellH * 0.1,
      );
      canvas.drawRect(
        Rect.fromLTWH(origin.dx, origin.dy, dotW * 5, dotH * 8),
        faint,
      );
      if (!on || c >= line.length) continue;
      final code = line.codeUnitAt(c);
      final rowsBits = code >= 0xE000 && code <= 0xE007
          ? (custom.length > code - 0xE000
                ? custom[code - 0xE000] as List
                : null)
          : glyphFor(code);
      if (rowsBits == null) continue;
      for (var y = 0; y < 8 && y < rowsBits.length; y++) {
        final bits = (rowsBits[y] as num).toInt();
        for (var x = 0; x < 5; x++) {
          if (bits & (0x10 >> x) == 0) continue;
          canvas.drawRect(
            Rect.fromLTWH(
              origin.dx + x * dotW,
              origin.dy + y * dotH,
              dotW * 0.9,
              dotH * 0.9,
            ),
            ink,
          );
        }
      }
    }
  }
}

void _dht(Canvas canvas, Rect body, Map<String, Object?> s, TextStyle t) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, _boardCorner),
    Paint()..color = PartColors.dht,
  );
  final grille = Paint()..color = PartColors.dhtGrille;
  for (var y = 0; y < 4; y++) {
    for (var x = 0; x < 3; x++) {
      canvas.drawRect(
        Rect.fromLTWH(body.left + 8 + x * 9, body.top + 6 + y * 7, 6, 4),
        grille,
      );
    }
  }
  _label(
    canvas,
    '${_num(s['temperature'], 22.5).toStringAsFixed(1)}\u00b0C\n${_num(s['humidity'], 45).round()}%',
    Offset(body.center.dx, body.bottom - 10),
    t.copyWith(color: PartColors.dhtInk, fontSize: 8, height: 1),
  );
}

void _sonar(Canvas canvas, Rect body, Map<String, Object?> s, TextStyle t) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, _boardCorner),
    Paint()..color = PartColors.module,
  );
  for (final dy in [0.3, 0.7]) {
    final c = Offset(body.right - 18, body.top + body.height * dy);
    canvas.drawCircle(c, 12, Paint()..color = PartColors.sonarRim);
    canvas.drawCircle(c, 7, Paint()..color = PartColors.sonarCore);
  }
  _label(
    canvas,
    '${_num(s['distance_cm'], 100).round()} cm',
    Offset(body.left + 15, body.center.dy),
    t.copyWith(color: PartColors.onPart, fontSize: 9),
  );
}

void _motor(Canvas canvas, Rect body, Map<String, Object?> s) {
  final c = body.center;
  canvas.drawCircle(c, 24, Paint()..color = PartColors.motor);
  canvas.drawCircle(c, 5, Paint()..color = PartColors.motorShaft);
  final speed = _num(s['speed'], 0);
  if (speed.abs() > 0.02) {
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: 16),
      0,
      pi * speed.sign,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = PartColors.motorTurn,
    );
  }
}

void _module(Canvas canvas, Rect body, String name, TextStyle t) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, const Radius.circular(4)),
    Paint()..color = PartColors.module,
  );
  // A long, narrow body, a DIP chip's, has its name along its length, as
  // a chip prints it.
  final along = body.height > 1.6 * body.width;
  if (along) {
    canvas
      ..save()
      ..translate(body.center.dx, body.center.dy)
      ..rotate(-pi / 2)
      ..translate(-body.center.dx, -body.center.dy);
    body = Rect.fromCenter(
      center: body.center,
      width: body.height,
      height: body.width,
    );
  }
  // The name stays on the module's own board, cut short when it is long,
  // so it never runs over the parts beside it.
  final tp = TextPainter(
    text: TextSpan(
      text: name,
      style: t.copyWith(color: PartColors.onPart),
    ),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
    maxLines: body.height > 2.4 * (t.fontSize ?? 10) ? 2 : 1,
    ellipsis: '\u2026',
  )..layout(maxWidth: max(body.width - 4, 1));
  tp.paint(canvas, body.center - Offset(tp.width / 2, tp.height / 2));
  tp.dispose();
  if (along) canvas.restore();
}

/// The 5 x 8 rows of a character on the LCD's own character set, for the
/// printable ASCII range; null for a code it has no picture of.
List<int>? glyphFor(int code) {
  if (code < 0x20 || code > 0x7e) return null;
  final g = _font[code - 0x20];
  return [...g, 0];
}

// The HD44780's 5 x 7 characters, ASCII 0x20 to 0x7e, each row a 5-bit
// value with the left dot the highest bit.
const _font = <List<int>>[
  [0, 0, 0, 0, 0, 0, 0],
  [4, 4, 4, 4, 0, 0, 4],
  [10, 10, 10, 0, 0, 0, 0],
  [10, 10, 31, 10, 31, 10, 10],
  [4, 15, 20, 14, 5, 30, 4],
  [24, 25, 2, 4, 8, 19, 3],
  [12, 18, 20, 8, 21, 18, 13],
  [12, 4, 8, 0, 0, 0, 0],
  [2, 4, 8, 8, 8, 4, 2],
  [8, 4, 2, 2, 2, 4, 8],
  [0, 4, 21, 14, 21, 4, 0],
  [0, 4, 4, 31, 4, 4, 0],
  [0, 0, 0, 0, 12, 4, 8],
  [0, 0, 0, 31, 0, 0, 0],
  [0, 0, 0, 0, 0, 12, 12],
  [0, 1, 2, 4, 8, 16, 0],
  [14, 17, 19, 21, 25, 17, 14],
  [4, 12, 4, 4, 4, 4, 14],
  [14, 17, 1, 2, 4, 8, 31],
  [31, 2, 4, 2, 1, 17, 14],
  [2, 6, 10, 18, 31, 2, 2],
  [31, 16, 30, 1, 1, 17, 14],
  [6, 8, 16, 30, 17, 17, 14],
  [31, 1, 2, 4, 8, 8, 8],
  [14, 17, 17, 14, 17, 17, 14],
  [14, 17, 17, 15, 1, 2, 12],
  [0, 12, 12, 0, 12, 12, 0],
  [0, 12, 12, 0, 12, 4, 8],
  [2, 4, 8, 16, 8, 4, 2],
  [0, 0, 31, 0, 31, 0, 0],
  [8, 4, 2, 1, 2, 4, 8],
  [14, 17, 1, 2, 4, 0, 4],
  [14, 17, 1, 13, 21, 21, 14],
  [14, 17, 17, 17, 31, 17, 17],
  [30, 17, 17, 30, 17, 17, 30],
  [14, 17, 16, 16, 16, 17, 14],
  [28, 18, 17, 17, 17, 18, 28],
  [31, 16, 16, 30, 16, 16, 31],
  [31, 16, 16, 30, 16, 16, 16],
  [14, 17, 16, 23, 17, 17, 15],
  [17, 17, 17, 31, 17, 17, 17],
  [14, 4, 4, 4, 4, 4, 14],
  [7, 2, 2, 2, 2, 18, 12],
  [17, 18, 20, 24, 20, 18, 17],
  [16, 16, 16, 16, 16, 16, 31],
  [17, 27, 21, 21, 17, 17, 17],
  [17, 17, 25, 21, 19, 17, 17],
  [14, 17, 17, 17, 17, 17, 14],
  [30, 17, 17, 30, 16, 16, 16],
  [14, 17, 17, 17, 21, 18, 13],
  [30, 17, 17, 30, 20, 18, 17],
  [15, 16, 16, 14, 1, 1, 30],
  [31, 4, 4, 4, 4, 4, 4],
  [17, 17, 17, 17, 17, 17, 14],
  [17, 17, 17, 17, 17, 10, 4],
  [17, 17, 17, 21, 21, 21, 10],
  [17, 17, 10, 4, 10, 17, 17],
  [17, 17, 17, 10, 4, 4, 4],
  [31, 1, 2, 4, 8, 16, 31],
  [14, 8, 8, 8, 8, 8, 14],
  [17, 10, 31, 4, 31, 4, 4],
  [14, 2, 2, 2, 2, 2, 14],
  [4, 10, 17, 0, 0, 0, 0],
  [0, 0, 0, 0, 0, 0, 31],
  [8, 4, 2, 0, 0, 0, 0],
  [0, 0, 14, 1, 15, 17, 15],
  [16, 16, 22, 25, 17, 17, 30],
  [0, 0, 14, 16, 16, 17, 14],
  [1, 1, 13, 19, 17, 17, 15],
  [0, 0, 14, 17, 31, 16, 14],
  [6, 9, 8, 28, 8, 8, 8],
  [0, 15, 17, 17, 15, 1, 14],
  [16, 16, 22, 25, 17, 17, 17],
  [4, 0, 12, 4, 4, 4, 14],
  [2, 0, 6, 2, 2, 18, 12],
  [16, 16, 18, 20, 24, 20, 18],
  [12, 4, 4, 4, 4, 4, 14],
  [0, 0, 26, 21, 21, 17, 17],
  [0, 0, 22, 25, 17, 17, 17],
  [0, 0, 14, 17, 17, 17, 14],
  [0, 0, 30, 17, 30, 16, 16],
  [0, 0, 13, 19, 15, 1, 1],
  [0, 0, 22, 25, 16, 16, 16],
  [0, 0, 14, 16, 14, 1, 30],
  [8, 8, 28, 8, 8, 9, 6],
  [0, 0, 17, 17, 17, 19, 13],
  [0, 0, 17, 17, 17, 10, 4],
  [0, 0, 17, 17, 21, 21, 10],
  [0, 0, 17, 10, 4, 10, 17],
  [0, 0, 17, 17, 15, 1, 14],
  [0, 0, 31, 2, 4, 8, 31],
  [2, 4, 4, 8, 4, 4, 2],
  [4, 4, 4, 4, 4, 4, 4],
  [8, 4, 4, 2, 4, 4, 8],
  [0, 4, 2, 31, 2, 4, 0],
];

/// The OLED's panel, pixel by pixel, from the `panel` bytes the part
/// reports: one byte for each 8 rows of a column, a page at a time.
void _oled(Canvas canvas, Rect body, Map<String, Object?> s) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, _boardCorner),
    Paint()..color = PartColors.oledBoard,
  );
  final w = _num(s['width'], 128).toInt();
  final h = _num(s['height'], 64).toInt();
  final glass = body.deflate(4);
  final cell = min(glass.width / w, glass.height / h);
  final screen = Rect.fromCenter(
    center: glass.center,
    width: cell * w,
    height: cell * h,
  );
  canvas.drawRect(screen, Paint()..color = PartColors.oledGlass);
  final panel = s['panel'] as List? ?? const [];
  if (s['on'] != true) return;
  final ink = Paint()..color = PartColors.oledLit;
  for (var page = 0; page * 8 < h; page++) {
    for (var x = 0; x < w; x++) {
      final i = page * w + x;
      if (i >= panel.length) return;
      final bits = (panel[i] as num).toInt();
      if (bits == 0) continue;
      for (var b = 0; b < 8; b++) {
        if (bits & (1 << b) == 0) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            screen.left + x * cell,
            screen.top + (page * 8 + b) * cell,
            cell,
            cell,
          ),
          ink,
        );
      }
    }
  }
}

/// The strip's LEDs in a row, each in the colour it shows.
void _strip(Canvas canvas, Rect body, Map<String, Object?> s) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, const Radius.circular(2)),
    Paint()..color = PartColors.buzzer,
  );
  final colors = s['colors'] as List? ?? const [];
  if (colors.isEmpty) return;
  final across = body.width >= body.height;
  final n = colors.length;
  final step = (across ? body.width : body.height) / n;
  final r = min(step, across ? body.height : body.width) * 0.35;
  for (var i = 0; i < n; i++) {
    final c = across
        ? Offset(body.left + step * (i + 0.5), body.center.dy)
        : Offset(body.center.dx, body.top + step * (i + 0.5));
    final color = _hex(colors[i]);
    canvas.drawCircle(c, r, Paint()..color = PartColors.knobFace);
    if (color.toARGB32() & 0xFFFFFF != 0) {
      canvas.drawCircle(c, r * 0.8, Paint()..color = color);
    }
  }
}

/// The PIR's board with its dome, lit while its output is high.
void _pir(Canvas canvas, Rect body, Map<String, Object?> s) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, _boardCorner),
    Paint()..color = PartColors.lcdBoard,
  );
  final r = min(body.width, body.height) * 0.4;
  canvas.drawCircle(body.center, r, Paint()..color = PartColors.pirDome);
  if (s['out'] == true) {
    canvas.drawCircle(body.center, r * 0.35, Paint()..color = PartColors.pirOn);
  }
}

/// An IR LED's dark lens, with the violet a camera sees while it is lit.
void _irLed(Canvas canvas, Rect body, bool lit) {
  final c = body.center;
  final r = min(body.width, body.height) / 2;
  if (lit) {
    canvas.drawCircle(
      c,
      r * 1.4,
      Paint()..color = PartColors.irGlow.withValues(alpha: 0.35),
    );
  }
  canvas.drawCircle(c, r, Paint()..color = PartColors.irLens);
  if (lit) canvas.drawCircle(c, r * 0.5, Paint()..color = PartColors.irGlow);
  canvas.drawCircle(
    c - Offset(r * 0.35, r * 0.35),
    r * 0.25,
    Paint()..color = PartColors.domeShine,
  );
}

/// An IR receiver: a black case with its lens dome, lit while a burst
/// arrives, and the last code it heard beneath.
void _irReceiver(
  Canvas canvas,
  Rect body,
  Map<String, Object?> s,
  TextStyle t,
) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, _boardCorner),
    Paint()..color = PartColors.buzzer,
  );
  final r = min(body.width, body.height) * 0.3;
  final lens = Offset(body.center.dx, body.top + body.height * 0.4);
  canvas.drawCircle(lens, r, Paint()..color = PartColors.irLens);
  if (s['receiving'] == true) {
    canvas.drawCircle(lens, r * 0.5, Paint()..color = PartColors.irGlow);
  }
  final code = s['last_code'];
  if (code is String) {
    _label(
      canvas,
      code.split(' ').first,
      Offset(body.center.dx, body.bottom - body.height * 0.15),
      t.copyWith(color: PartColors.onPart),
    );
  }
}

/// A handheld remote: its keys in a grid, the held one lit.
void _irRemote(Canvas canvas, Rect body, Map<String, Object?> s) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, _boardCorner),
    Paint()..color = PartColors.buttonBase,
  );
  final face = body.deflate(min(body.width, body.height) * 0.12);
  canvas.drawCircle(
    Offset(face.center.dx, face.top),
    face.width * 0.06,
    Paint()..color = PartColors.irLens,
  );
  const rows = 7, cols = 3;
  final cell = Size(face.width / cols, (face.height * 0.85) / rows);
  final r = min(cell.width, cell.height) * 0.3;
  final held = s['held'] != null;
  for (var y = 0; y < rows; y++) {
    for (var x = 0; x < cols; x++) {
      final c = Offset(
        face.left + cell.width * (x + 0.5),
        face.top + face.height * 0.15 + cell.height * (y + 0.5),
      );
      canvas.drawCircle(c, r, Paint()..color = PartColors.knobFace);
    }
  }
  if (held) {
    canvas.drawCircle(
      Offset(face.center.dx, face.top),
      face.width * 0.06,
      Paint()..color = PartColors.irGlow,
    );
  }
}

/// A 433 MHz module: a green board with its coil, and a light while it
/// sends or hears the carrier.
void _rfModule(Canvas canvas, Rect body, bool active) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, _boardCorner),
    Paint()..color = PartColors.lcdBoard,
  );
  final r = min(body.width, body.height) * 0.18;
  final coil = Offset(body.center.dx, body.top + body.height * 0.35);
  canvas.drawCircle(
    coil,
    r,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.4
      ..color = PartColors.coil,
  );
  canvas.drawCircle(
    Offset(body.center.dx, body.bottom - body.height * 0.2),
    r * 0.5,
    Paint()..color = active ? PartColors.pirOn : PartColors.unlit,
  );
}

/// A remote socket: a white case with its two holes, and its light on
/// while it is switched on.
void _socket(Canvas canvas, Rect body, bool on) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, _boardCorner),
    Paint()..color = PartColors.socket,
  );
  final r = min(body.width, body.height) * 0.32;
  final c = body.center;
  canvas.drawCircle(
    c,
    r,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.12
      ..color = PartColors.sonarRim,
  );
  for (final dx in [-0.4, 0.4]) {
    canvas.drawCircle(
      c + Offset(r * dx, 0),
      r * 0.14,
      Paint()..color = PartColors.socketHole,
    );
  }
  canvas.drawCircle(
    Offset(body.right - body.width * 0.15, body.top + body.height * 0.15),
    r * 0.15,
    Paint()..color = on ? PartColors.buttonPressed : PartColors.unlit,
  );
}

/// The RC522: a blue board with its antenna loops, lit while a card is on
/// it.
void _reader(Canvas canvas, Rect body, bool card) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, _boardCorner),
    Paint()..color = PartColors.module,
  );
  final loop = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2
    ..color = PartColors.coil;
  for (var i = 0; i < 3; i++) {
    final inset = min(body.width, body.height) * (0.12 + 0.07 * i);
    canvas.drawRect(body.deflate(inset), loop);
  }
  if (card) {
    canvas.drawCircle(
      body.center,
      min(body.width, body.height) * 0.1,
      Paint()..color = PartColors.buttonPressed,
    );
  }
}

/// A card with its antenna coil, outlined while it is on the reader.
void _card(Canvas canvas, Rect body, bool tapped) {
  final card = RRect.fromRectAndRadius(body, _boardCorner);
  canvas.drawRRect(card, Paint()..color = PartColors.socket);
  canvas.drawRect(
    body.deflate(min(body.width, body.height) * 0.2),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = PartColors.coil,
  );
  if (tapped) {
    canvas.drawRRect(
      card,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = PartColors.buttonPressed,
    );
  }
}

/// The LD2410: a small dark board with its antenna patches, and its light
/// while OUT is high.
void _radar(Canvas canvas, Rect body, bool out) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, _boardCorner),
    Paint()..color = PartColors.buttonBase,
  );
  final w = body.width * 0.14, h = body.height * 0.22;
  final patch = Paint()..color = PartColors.coil;
  for (var i = 0; i < 3; i++) {
    canvas.drawRect(
      Rect.fromLTWH(
        body.left + body.width * (0.15 + 0.25 * i),
        body.top + body.height * 0.2,
        w,
        h,
      ),
      patch,
    );
  }
  canvas.drawCircle(
    Offset(body.center.dx, body.bottom - body.height * 0.22),
    min(body.width, body.height) * 0.08,
    Paint()..color = out ? PartColors.pirOn : PartColors.unlit,
  );
}

/// A level shifter: a small board with a MOSFET per channel, each lit
/// while its channel is pulled low.
void _shifter(Canvas canvas, Rect body, Map<String, Object?> s) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(body, _boardCorner),
    Paint()..color = PartColors.module,
  );
  final across = body.width >= body.height;
  for (var i = 0; i < 4; i++) {
    final f = (i + 0.5) / 4;
    final c = across
        ? Offset(body.left + body.width * f, body.center.dy)
        : Offset(body.center.dx, body.top + body.height * f);
    final size = min(body.width, body.height) * 0.3;
    canvas.drawRect(
      Rect.fromCenter(center: c, width: size, height: size),
      Paint()
        ..color = s['ch${i + 1}'] == 'low'
            ? PartColors.buttonPressed
            : PartColors.buzzer,
    );
  }
}
