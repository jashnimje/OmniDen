/// The drawing of a running circuit, as the breadboard or the schematic,
/// with taps: hold a button to press it, and with the meter on, tap a net
/// or a part to read it.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import '../design/design.dart';
import 'breadboard_layout.dart';
import 'breadboard_painter.dart';
import 'schematic.dart';
import '../design/canvas/sim_colors.dart';
import 'sim_controller.dart';
import 'sim_labels.dart';
import 'sim_panels.dart' show HoldPress;
import 'part_names.dart';

enum CircuitViewKind { breadboard, schematic }

class CircuitView extends StatefulWidget {
  const CircuitView({
    super.key,
    required this.controller,
    this.kind = CircuitViewKind.breadboard,
    this.probing = false,
    this.maxScale = 1.4,
    this.maxHeight = 0.55,
    this.readableScale = 1.0,
    this.builtNets,
  });

  final SimController controller;
  final CircuitViewKind kind;

  /// Taps read the meter instead of working the parts.
  final bool probing;

  /// The most the drawing grows past its own size on a wide screen.
  final double maxScale;

  /// The most of the screen's height the drawing takes, so the controls
  /// under it stay in view.
  final double maxHeight;

  /// The size [maxHeight] never shrinks the drawing below, so the holes
  /// stay big enough to read on a short, wide screen. Only the width can
  /// make it smaller.
  final double readableScale;

  /// Draws only the wires on these nets, as built so far: the wires of
  /// steps 1 to n of a lesson's wiring. Null draws every wire.
  final Set<int>? builtNets;

  @override
  State<CircuitView> createState() => _CircuitViewState();
}

class _CircuitViewState extends State<CircuitView> {
  late final BreadboardLayout _breadboard = BreadboardLayout.of(
    widget.controller.circuit,
    widget.controller.wiring,
  );
  SchematicLayout? _schematic;

  SimController get _c => widget.controller;

  SchematicLayout get _sch =>
      _schematic ??= SchematicLayout.of(_c.circuit, _c.wiring);

  Size get _size =>
      widget.kind == CircuitViewKind.breadboard ? _breadboard.size : _sch.size;

  bool get _breadboardShown => widget.kind == CircuitViewKind.breadboard;

  String? _partAt(Offset at) =>
      _breadboardShown ? _breadboard.partAt(at)?.id : _sch.partAt(at)?.id;

  /// With the meter on, a tap reads the wire or part under it.
  void _probe(Offset at) {
    final part = _partAt(at);
    final net = _breadboardShown ? _breadboard.netAt(at) : _sch.netAt(at);
    if (net != null) {
      _c.setProbe(NetProbe(net));
    } else if (part != null) {
      _c.setProbe(PartProbe(part));
    }
  }

  /// The push button under [at], when there is one.
  String? _buttonAt(Offset at) {
    final id = _partAt(at);
    final kind = id == null ? null : _c.wiring.parts[id]?.kind;
    if (kind == null || !kind.controls.any((c) => c.name == 'pressed')) {
      return null;
    }
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final colors = SimColors.of(context);
    final text = OmniText.labelMedium.copyWith(
      fontFamilyFallback: const ['Roboto', 'Helvetica'],
    );
    final labelScale = simLabelScaler(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = _size;
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : size.width;
        final tallest = MediaQuery.sizeOf(context).height * widget.maxHeight;
        // As wide as there is room for, up to maxScale, and only as short
        // as the screen's height asks while the holes stay readable.
        final scale = min(
          min(width / size.width, widget.maxScale),
          max(tallest / size.height, widget.readableScale),
        );
        final drawn = Size(size.width * scale, size.height * scale);
        final breadboard = widget.kind == CircuitViewKind.breadboard;
        return Center(
          child: ListenableBuilder(
            listenable: _c.drawing,
            builder: (context, _) => Semantics(
              key: ValueKey(breadboard ? 'sim-breadboard' : 'sim-schematic'),
              label: describeCircuit(_c, breadboard: breadboard),
              image: true,
              child: ExcludeSemantics(
                child: GestureDetector(
                  onTapUp: widget.probing
                      ? (d) => _probe(d.localPosition / scale)
                      : null,
                  child: HoldPress(
                    accepts: (at) =>
                        !widget.probing && _buttonAt(at / scale) != null,
                    onPress: (at) {
                      if (_buttonAt(at / scale) case final id?) {
                        _c.control(id, 'pressed', true);
                      }
                    },
                    onRelease: (at) {
                      if (_buttonAt(at / scale) case final id?) {
                        _c.control(id, 'pressed', false);
                      }
                    },
                    child: SizedBox.fromSize(
                      size: drawn,
                      child: breadboard
                          ? Stack(
                              children: [
                                RepaintBoundary(
                                  child: CustomPaint(
                                    size: drawn,
                                    painter: BreadboardBackPainter(
                                      _breadboard,
                                      colors,
                                      text,
                                      litNet: switch (_c.probe) {
                                        NetProbe(:final net) => net,
                                        _ => null,
                                      },
                                      litNets: _c.lit,
                                      builtNets: widget.builtNets,
                                      textScaler: labelScale,
                                    ),
                                  ),
                                ),
                                CustomPaint(
                                  size: drawn,
                                  painter: BreadboardFrontPainter(
                                    _breadboard,
                                    _c,
                                    colors,
                                    text,
                                    textScaler: labelScale,
                                  ),
                                ),
                              ],
                            )
                          : CustomPaint(
                              size: drawn,
                              painter: SchematicPainter(
                                _sch,
                                _c,
                                colors,
                                text,
                                textScaler: labelScale,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// What the drawing shows, for screen readers: each part and what it is
/// doing now.
String describeCircuit(SimController c, {required bool breadboard}) {
  final parts = [
    for (final p in c.circuit.parts)
      describePart(
        partName(p.id, kind: p.kind, label: p.label),
        p.kind,
        c.parts[p.id] ?? const {},
      ),
  ];
  final view = breadboard ? 'Breadboard view' : 'Schematic view';
  if (parts.isEmpty) {
    return '$view of the ${c.board.name}, with nothing wired to it.';
  }
  return '$view of the ${c.board.name}. ${parts.join('. ')}.';
}

String describePart(String name, String kind, Map<String, Object?> s) {
  num n(String k) => (s[k] as num?) ?? 0;
  return switch (kind) {
    // The name already says it is an LED ("LED 1").
    'led' =>
      n('brightness') > 0.05
          ? '$name lit, ${n('current_ma').toStringAsFixed(1)} mA'
          : '$name off',
    'rgb_led' => '$name ${s['color']}',
    'button' => '$name ${s['pressed'] == true ? 'pressed' : 'not pressed'}',
    'knob' => '$name turned to ${(n('position') * 100).round()}%',
    'light_sensor' => '$name sees ${n('lux').round()} lux',
    'buzzer' =>
      s['sounding'] == true
          ? '$name sounding at ${n('frequency_hz').round()} Hz'
          : '$name quiet',
    'servo' => '$name arm at ${n('angle').round()} degrees',
    'lcd1602_i2c' =>
      '$name shows ${[for (final l in (s['lines'] as List? ?? const [])) '"${'$l'.trimRight()}"'].join(' and ')}',
    'dht22' =>
      '$name reads ${n('temperature').toStringAsFixed(1)}\u00b0C and ${n('humidity').round()}% humidity',
    'hcsr04' => '$name sees something ${n('distance_cm').round()} cm away',
    'motor' => '$name at ${n('rpm').round()} rpm',
    'relay' => '$name ${s['energized'] == true ? 'on' : 'off'}',
    _ => name,
  };
}
