/// The pieces round the drawing: a control on every input part, the run
/// bar (run, pause, step, reset, speed and the simulated time), the
/// problems strip, and the watcher that pauses the run off screen.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_catalog/omniden_catalog.dart' show MakerCap;
import 'package:omniden_sim/omniden_sim.dart' hide Switch;

import '../design/design.dart';
import '../../api/session_calls.dart' show stepDuration;
import 'sim_controller.dart';
import 'part_names.dart';

/// One control for every input on every part: hold a button, drag a knob,
/// a light level, a temperature, a humidity or a distance.
class SimControls extends StatelessWidget {
  const SimControls({super.key, required this.controller});

  final SimController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final rows = <Widget>[];
    for (final p in c.circuit.parts) {
      final kind = partKindById[p.kind]!;
      final name = partName(p.id, kind: p.kind, label: p.label);
      for (final def in kind.controls) {
        rows.add(switch (def.kind) {
          ControlKind.momentary => _HoldButton(
            key: ValueKey('sim-press-${p.id}'),
            label: 'Hold to press $name',
            pressed: c.parts[p.id]?['pressed'] == true,
            onChanged: (down) => c.control(p.id, def.name, down),
          ),
          ControlKind.toggle => OmniListRow(
            key: ValueKey('sim-toggle-${p.id}'),
            title: '$name ${def.label ?? def.name}',
            divider: false,
            trailing: Switch(
              value: c.parts[p.id]?[def.name] == true,
              onChanged: (v) => c.control(p.id, def.name, v),
            ),
          ),
          ControlKind.range => _RangeControl(
            key: ValueKey('sim-range-${p.id}-${def.name}'),
            controller: c,
            part: p.id,
            name: name,
            def: def,
          ),
          // Text a part takes in, as a phone sends it over Bluetooth.
          ControlKind.text => OmniListRow(
            key: ValueKey('sim-text-${p.id}-${def.name}'),
            icon: Symbols.send_rounded,
            title: 'Send text to $name',
            subtitle: def.label,
            chevron: true,
            divider: false,
            onTap: () async {
              final text = await showPromptSheet(
                context,
                title: 'Send text to $name',
                label: def.label ?? 'Text',
                action: 'Send',
              );
              if (text != null && text.isNotEmpty) {
                c.control(p.id, def.name, text);
              }
            },
          ),
        });
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: OmniSpace.sm,
      runSpacing: OmniSpace.sm,
      children: [
        for (final r in rows)
          r is _RangeControl ? SizedBox(width: double.infinity, child: r) : r,
      ],
    );
  }
}

/// Pressed while the finger is down, as a push button is.
class _HoldButton extends StatelessWidget {
  const _HoldButton({
    super.key,
    required this.label,
    required this.pressed,
    required this.onChanged,
  });

  final String label;
  final bool pressed;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    return Semantics(
      button: true,
      label: label,
      onTap: () {
        onChanged(true);
        Future<void>.delayed(HoldPress.shortest, () => onChanged(false));
      },
      child: HoldPress(
        onPress: (_) => onChanged(true),
        onRelease: (_) => onChanged(false),
        child: AnimatedContainer(
          duration: OmniMotion.of(context, OmniMotion.fast),
          constraints: const BoxConstraints(minHeight: OmniTarget.min),
          padding: const EdgeInsets.symmetric(horizontal: OmniGap.field),
          decoration: BoxDecoration(
            color: pressed ? palette.accent : palette.accentSoft,
            borderRadius: BorderRadius.circular(OmniRadii.button),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Symbols.touch_app_rounded,
                size: OmniIconSize.control,
                color: pressed ? palette.onAccent : palette.onAccentSoft,
              ),
              const SizedBox(width: OmniGap.inline),
              Flexible(
                child: Text(
                  label,
                  style: OmniText.label.copyWith(
                    color: pressed ? palette.onAccent : palette.onAccentSoft,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RangeControl extends StatelessWidget {
  const _RangeControl({
    super.key,
    required this.controller,
    required this.part,
    required this.name,
    required this.def,
  });

  final SimController controller;
  final String part;
  final String name;
  final ControlDef def;

  /// Light levels run from dark to sunlight, so the slider moves through
  /// them by powers of ten.
  bool get _log => def.name == 'lux';

  String _format(double v) => switch (def.name) {
    'position' => '${(v * 100).round()}%',
    'lux' => '${_fromSlider(v).round()} lux',
    'temperature' => '${v.toStringAsFixed(1)}\u00b0C',
    'humidity' => '${v.round()}%',
    'distance_cm' => '${v.round()} cm',
    _ => def.unit == null ? v.toStringAsFixed(1) : '${v.round()} ${def.unit}',
  };

  double _toSlider(double v) =>
      _log ? log(max(v, 1)) / ln10 : v.clamp(def.min, def.max).toDouble();

  double _fromSlider(double v) => _log ? pow(10, v).toDouble() : v;

  String get _what => switch (def.name) {
    'position' => 'turn',
    'lux' => 'light',
    'temperature' => 'temperature',
    'humidity' => 'humidity',
    'distance_cm' => 'distance',
    _ => def.label ?? def.name,
  };

  @override
  Widget build(BuildContext context) {
    final value = controller.parts[part]?[def.name];
    final current = (value as num?)?.toDouble() ?? def.min.toDouble();
    final lo = _log ? 0.0 : def.min.toDouble();
    final hi = _log
        ? log(max(def.max.toDouble(), 10)) / ln10
        : def.max.toDouble();
    void send(double v) => controller.control(part, def.name, _fromSlider(v));
    // One slider on a part reads as the part ("Light sensor 300 lux");
    // two say which is which ("DHT22 temperature", "DHT22 humidity").
    final ranges = partKindById[controller.wiring.parts[part]?.kind.id]
        ?.controls
        .where((c) => c.kind == ControlKind.range)
        .length;
    return OmniLabelledSlider(
      label: (ranges ?? 1) > 1 ? '$name $_what' : name,
      value: _toSlider(current).clamp(lo, hi),
      min: lo,
      max: hi,
      format: _format,
      onChanged: send,
      onChangeEnd: send,
    );
  }
}

/// A press that holds while the finger stays down, but only once the
/// finger has stayed put for a moment: a scroll that starts on it never
/// presses it, and a quick tap still holds long enough for a program to
/// see it. Each finger is its own press, so two buttons can be held.
class HoldPress extends StatefulWidget {
  const HoldPress({
    super.key,
    required this.child,
    required this.onPress,
    required this.onRelease,
    this.accepts,
  });

  final Widget child;

  /// A finger pressed, with where it went down, in local units; the same
  /// point comes to [onRelease] when it lifts.
  final ValueChanged<Offset> onPress;
  final ValueChanged<Offset> onRelease;

  /// Whether a finger down at this local point presses at all.
  final bool Function(Offset local)? accepts;

  /// How long a finger stays put before it presses.
  static const settle = Duration(milliseconds: 80);

  /// The shortest press a tap makes, so a debounced button sees it.
  static const shortest = Duration(milliseconds: 150);

  @override
  State<HoldPress> createState() => _HoldPressState();
}

class _HoldPressState extends State<HoldPress> {
  final _waiting = <int, (Offset, Offset, Timer)>{};

  /// Each pressed finger, where it went down, and whether it has held
  /// for [HoldPress.shortest] yet.
  final _down = <int, (Offset, Timer)>{};
  final _lifted = <int>{};

  void _onDown(PointerDownEvent e) {
    if (widget.accepts?.call(e.localPosition) == false) return;
    _waiting[e.pointer] = (
      e.position,
      e.localPosition,
      Timer(HoldPress.settle, () => _press(e.pointer)),
    );
  }

  void _press(int pointer) {
    final w = _waiting.remove(pointer);
    if (w == null || !mounted) return;
    w.$3.cancel();
    _down[pointer] = (
      w.$2,
      Timer(HoldPress.shortest, () {
        // A finger that lifted early lets go once the press was seen.
        if (_lifted.remove(pointer)) _release(pointer);
      }),
    );
    widget.onPress(w.$2);
  }

  void _onMove(PointerMoveEvent e) {
    final w = _waiting[e.pointer];
    // Moving before the press lands is a scroll or a pan, not a press.
    if (w != null && (e.position - w.$1).distance > kTouchSlop) {
      w.$3.cancel();
      _waiting.remove(e.pointer);
    }
  }

  void _onUp(PointerEvent e, {bool cancelled = false}) {
    if (_waiting[e.pointer] case (_, _, final timer)) {
      timer.cancel();
      if (cancelled) {
        _waiting.remove(e.pointer);
        return;
      }
      _press(e.pointer);
    }
    final down = _down[e.pointer];
    if (down == null) return;
    if (down.$2.isActive) {
      _lifted.add(e.pointer);
    } else {
      _release(e.pointer);
    }
  }

  void _release(int pointer) {
    final down = _down.remove(pointer);
    if (down != null) widget.onRelease(down.$1);
  }

  @override
  void dispose() {
    for (final (_, _, t) in _waiting.values) {
      t.cancel();
    }
    // Let go of every press, after the frame, as the tree is locked now.
    final release = widget.onRelease;
    final held = <Offset>[];
    for (final (at, timer) in _down.values) {
      timer.cancel();
      held.add(at);
    }
    if (held.isNotEmpty) {
      scheduleMicrotask(() {
        for (final at in held) {
          release(at);
        }
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: _onDown,
    onPointerMove: _onMove,
    onPointerUp: _onUp,
    onPointerCancel: (e) => _onUp(e, cancelled: true),
    child: widget.child,
  );
}

/// Run or pause, one step, reset, the speed, and the simulated time.
class SimRunBar extends StatelessWidget {
  const SimRunBar({super.key, required this.controller});

  final SimController controller;

  static const speeds = [0.25, 0.5, 1.0, 2.0, 5.0, 10.0];

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final palette = OmniPalette.of(context);
    final on = c.canRun;
    final stopped = c.halted != null;
    // A program that stopped runs again from the start.
    final going = c.wantsRun && !stopped;
    // Its own layer, so the ticking clock repaints only this row.
    // The controls keep their 48 dp, and the time sits after them on the
    // same line while it fits. With large text it goes under them whole,
    // never cut off.
    return RepaintBoundary(
      child: Wrap(
        spacing: OmniSpace.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OmniIconAction(
            key: const ValueKey('sim-run'),
            icon: going ? Symbols.pause_rounded : OmniIcons.play,
            label: going
                ? 'Pause'
                : stopped
                ? 'Run again from the start'
                : 'Run',
            color: palette.accent,
            selected: going,
            why: c.whyNot(going ? MakerCap.pause : MakerCap.run),
            onPressed:
                !on || c.whyNot(going ? MakerCap.pause : MakerCap.run) != null
                ? null
                : going
                ? c.pause
                : stopped
                ? () => c
                    ..reset()
                    ..run()
                : c.run,
          ),
          OmniIconAction(
            key: const ValueKey('sim-step'),
            icon: Symbols.skip_next_rounded,
            label: 'Step ${stepDuration.inMilliseconds} ms',
            why: c.whyNot(MakerCap.stepMs),
            onPressed: on && c.whyNot(MakerCap.stepMs) == null ? c.step : null,
          ),
          OmniIconAction(
            key: const ValueKey('sim-step-instruction'),
            icon: Symbols.step_into_rounded,
            label: 'Step one instruction',
            why: c.whyNot(MakerCap.stepInstruction),
            onPressed: on && c.whyNot(MakerCap.stepInstruction) == null
                ? c.stepInstruction
                : null,
          ),
          OmniIconAction(
            key: const ValueKey('sim-reset'),
            icon: Symbols.restart_alt_rounded,
            label: 'Start again',
            why: c.whyNot(MakerCap.reset),
            onPressed: on && c.whyNot(MakerCap.reset) == null ? c.reset : null,
          ),
          PopupMenuButton<double>(
            key: const ValueKey('sim-speed'),
            tooltip: c.whyNot(MakerCap.speed) ?? 'Speed',
            enabled: on && c.whyNot(MakerCap.speed) == null,
            onSelected: c.setSpeed,
            itemBuilder: (_) => [
              for (final s in speeds)
                CheckedPopupMenuItem(
                  key: ValueKey('sim-speed-$s'),
                  value: s,
                  checked: c.speed == s,
                  child: Text('${_speed(s)} speed'),
                ),
            ],
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: OmniTarget.min,
                minWidth: OmniTarget.min,
              ),
              child: Center(
                widthFactor: 1,
                child: Text(
                  _speed(c.speed),
                  style: OmniText.label.copyWith(color: palette.accent),
                ),
              ),
            ),
          ),
          // The time, with a slow run's real speed under it.
          Padding(
            padding: const EdgeInsets.only(left: OmniGap.inline),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  simTime(c.time),
                  key: const ValueKey('sim-time'),
                  semanticsLabel: 'Simulated time ${simTime(c.time)}',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.fade,
                  style: OmniText.number.copyWith(color: palette.muted),
                ),
                if (going && c.achieved > 0 && c.achieved < c.speed * 0.8)
                  Text(
                    '${c.achieved.toStringAsFixed(1)}x real time',
                    key: const ValueKey('sim-achieved'),
                    semanticsLabel:
                        'Running at ${c.achieved.toStringAsFixed(1)} times '
                        'real time',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style: OmniText.labelMedium.copyWith(color: palette.muted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _speed(double s) =>
      s == s.roundToDouble() ? '${s.round()}x' : '${s}x';
}

/// Simulated time as "0:03.250".
String simTime(Duration d) {
  final ms = d.inMilliseconds;
  final minutes = ms ~/ 60000;
  final seconds = (ms ~/ 1000) % 60;
  final rest = ms % 1000;
  return '$minutes:${seconds.toString().padLeft(2, '0')}.'
      '${rest.toString().padLeft(3, '0')}';
}

/// The wiring problems found, each one line with the physics under it.
/// Tapping one lights the part or pin at fault in the drawing.
class SimProblems extends StatelessWidget {
  const SimProblems({super.key, required this.controller});

  final SimController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.problems.isEmpty) return const SizedBox.shrink();
    final palette = OmniPalette.of(context);
    return Column(
      key: const ValueKey('sim-problems'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final p in c.problems)
          Padding(
            padding: const EdgeInsets.only(top: OmniGap.inline),
            child: Material(
              color: p.danger ? palette.badSoft : palette.warnSoft,
              borderRadius: BorderRadius.circular(OmniRadii.banner),
              child: InkWell(
                key: ValueKey('sim-problem-${p.code}'),
                borderRadius: BorderRadius.circular(OmniRadii.banner),
                onTap: () => c.select(p),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(OmniRadii.banner),
                    border: Border.all(
                      color: identical(c.selected, p)
                          ? (p.danger ? palette.bad : palette.warn)
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  padding: OmniInset.card,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        p.danger ? OmniIcons.error : OmniIcons.warning,
                        color: p.danger ? palette.bad : palette.warn,
                      ),
                      const SizedBox(width: OmniGap.item),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.message, style: OmniText.bodyStrong),
                            const SizedBox(height: OmniGap.text),
                            Text(p.physics, style: OmniText.captionOf(context)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Tells [controller] whether [child] is on screen: in a route that is in
/// front, with the app in the foreground, and scrolled into view. The run
/// pauses while no view of it is.
class SimVisibility extends StatefulWidget {
  const SimVisibility({
    super.key,
    required this.controller,
    required this.child,
  });

  final SimController controller;
  final Widget child;

  @override
  State<SimVisibility> createState() => _SimVisibilityState();
}

class _SimVisibilityState extends State<SimVisibility>
    with WidgetsBindingObserver {
  bool _ticking = true;
  AppLifecycleState? _app = WidgetsBinding.instance.lifecycleState;
  ScrollPosition? _scroll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ticking = TickerMode.valuesOf(context).enabled;
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != _scroll) {
      _scroll?.removeListener(_check);
      _scroll = scroll?..addListener(_check);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _app = state;
    _check();
  }

  bool _onScreen() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return false;
    final mine = box.localToGlobal(Offset.zero) & box.size;
    final port = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (port is! RenderBox || !port.hasSize) return true;
    final view = port.localToGlobal(Offset.zero) & port.size;
    return mine.overlaps(view);
  }

  void _check() {
    if (!mounted) return;
    // A desktop window out of focus is inactive but still in view, so
    // only a hidden or stopped app pauses the run.
    final shown = switch (_app) {
      AppLifecycleState.hidden ||
      AppLifecycleState.paused ||
      AppLifecycleState.detached => false,
      _ => true,
    };
    final visible = _ticking && shown && _onScreen();
    widget.controller.setVisible(this, visible);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll?.removeListener(_check);
    widget.controller.setVisible(this, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The simulator's tools as one segmented control while every label fits
/// its segment on one line, and as a wrapping row of chips when large
/// text would break a word ("Plotte r") across two lines.
class SimToolPicker<T> extends StatelessWidget {
  const SimToolPicker({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  final List<OmniSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      // The label as the segment draws it, in the theme's own font.
      final style = DefaultTextStyle.of(context).style
          .merge(OmniText.label.tabular);
      var widest = 0.0;
      for (final s in segments) {
        final painter = TextPainter(
          text: TextSpan(text: s.label, style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        widest = max(widest, painter.width);
        painter.dispose();
      }
      // A segment's label has its own padding and the pill's inset.
      final room =
          (constraints.maxWidth - 2 * OmniSpace.xs) / segments.length -
          2 * OmniSpace.sm;
      if (widest <= room) {
        return OmniSegmented<T>(
          segments: segments,
          selected: selected,
          onChanged: onChanged,
        );
      }
      return OmniChipRow.wraps(
        children: [
          for (final s in segments)
            OmniFilterChip(
              key: s.key,
              label: s.label,
              selected: s.value == selected,
              why: s.why,
              onTap: s.why == null ? () => onChanged(s.value) : null,
            ),
        ],
      );
    },
  );
}
