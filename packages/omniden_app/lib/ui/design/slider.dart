import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

/// A level: the [label] and the value on a 20 dp line, then a 48 dp
/// track whose fill grows from the left, with a handle at its end. It
/// moves as the finger moves
/// but reports [onChangeEnd] only on release, so a device gets one command
/// per gesture. Screen readers can step it up and down.
class OmniLabelledSlider extends StatefulWidget {
  const OmniLabelledSlider({
    super.key,
    required this.label,
    required this.value,
    required this.onChangeEnd,
    this.min = 0,
    this.max = 100,
    this.step,
    this.format,
    this.onChanged,
    this.fill,
    this.height = OmniTarget.min,
  });

  final String label;
  final double value;
  final double min;
  final double max;

  /// Values snap to this step; screen readers step by it (or 5% of the
  /// range without one).
  final double? step;

  /// The value as shown ("80%", "3000 K"). Defaults to the rounded number.
  final String Function(double value)? format;

  /// Null shows the slider disabled.
  final ValueChanged<double>? onChangeEnd;
  final ValueChanged<double>? onChanged;

  /// Paints the fill (the warmth gradient); a flat accent fill without it.
  final Gradient? fill;

  /// The track's height.
  final double height;

  /// The handle's colour: the body text on a flat fill, and the light's
  /// own ink on a warmth gradient, whose pale end the light body text of
  /// the dark theme would not read on.
  static Color handleColourOf(OmniPalette palette, {Gradient? gradient}) =>
      gradient == null ? palette.text : LightWhite.onWarm;

  @override
  State<OmniLabelledSlider> createState() => _OmniLabelledSliderState();
}

class _OmniLabelledSliderState extends State<OmniLabelledSlider> {
  late double _value = _clamp(widget.value);
  bool _dragging = false;

  double _clamp(double v) {
    final step = widget.step;
    final snapped = step == null || step <= 0
        ? v
        : widget.min + ((v - widget.min) / step).round() * step;
    return snapped.clamp(widget.min, widget.max).toDouble();
  }

  @override
  void didUpdateWidget(OmniLabelledSlider old) {
    super.didUpdateWidget(old);
    if (!_dragging && old.value != widget.value) _value = _clamp(widget.value);
  }

  double get _fraction => widget.max <= widget.min
      ? 0
      : (_value - widget.min) / (widget.max - widget.min);

  String _text(double v) => widget.format?.call(v) ?? '${v.round()}';

  /// Which tenth of the range [v] is in, so a drag clicks at each tenth.
  int _detent(double v) => widget.max <= widget.min
      ? 0
      : ((v - widget.min) / (widget.max - widget.min) * 10).floor();

  void _setFrom(Offset local, double width) {
    final f = (local.dx / width).clamp(0.0, 1.0);
    final v = _clamp(widget.min + f * (widget.max - widget.min));
    if (v == _value) return;
    if (_detent(v) != _detent(_value)) {
      unawaited(HapticFeedback.selectionClick());
    }
    setState(() => _value = v);
    widget.onChanged?.call(v);
  }

  void _end() {
    _dragging = false;
    widget.onChangeEnd?.call(_value);
  }

  void _nudge(int direction) {
    final step = widget.step ?? (widget.max - widget.min) / 20;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _value = _clamp(_value + direction * step));
    widget.onChangeEnd?.call(_value);
  }

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final enabled = widget.onChangeEnd != null;
    final step = widget.step ?? (widget.max - widget.min) / 20;
    final height = widget.height > OmniTarget.min
        ? widget.height
        : OmniTarget.min;
    final track = SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          final filled = width * _fraction;
          // The handle carries the edge a soft fill does not, 3 to 1 or
          // more on the fill it sits at the end of.
          final handle = (filled - _handleInset - _handleWidth).clamp(
            _handleInset,
            width - _handleInset - _handleWidth,
          );
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: enabled
                ? (d) {
                    _setFrom(d.localPosition, width);
                    _end();
                  }
                : null,
            onHorizontalDragStart: enabled
                ? (d) {
                    _dragging = true;
                    _setFrom(d.localPosition, width);
                  }
                : null,
            onHorizontalDragUpdate: enabled
                ? (d) => _setFrom(d.localPosition, width)
                : null,
            onHorizontalDragEnd: enabled ? (_) => _end() : null,
            // A tap also cancels the drag recogniser; sending then would
            // send the old value before onTapUp sends the new one.
            onHorizontalDragCancel: enabled
                ? () {
                    if (_dragging) _end();
                  }
                : null,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(height / 2),
              child: Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: palette.raised)),
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: filled,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: widget.fill == null ? palette.sliderFill : null,
                        gradient: widget.fill,
                      ),
                    ),
                  ),
                  Positioned(
                    left: handle,
                    top: (height - _handleHeight) / 2,
                    width: _handleWidth,
                    height: _handleHeight,
                    child: DecoratedBox(
                      key: const ValueKey('slider-handle'),
                      decoration: BoxDecoration(
                        color: OmniLabelledSlider.handleColourOf(
                          palette,
                          gradient: widget.fill,
                        ),
                        borderRadius: BorderRadius.circular(_handleWidth / 2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    return Semantics(
      slider: true,
      enabled: enabled,
      label: widget.label,
      value: _text(_value),
      increasedValue: _text(_clamp(_value + step)),
      decreasedValue: _text(_clamp(_value - step)),
      onIncrease: enabled ? () => _nudge(1) : null,
      onDecrease: enabled ? () => _nudge(-1) : null,
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // The words sit above the track, so no fill colour ever runs
            // under them.
            Row(
              key: const ValueKey('slider-words'),
              children: [
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OmniText.label.copyWith(color: palette.text),
                  ),
                ),
                const SizedBox(width: OmniGap.inline),
                Text(
                  _text(_value),
                  style: OmniText.bodyMedium.tabular.copyWith(
                    color: palette.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: OmniGap.inline),
            KeyedSubtree(key: const ValueKey('slider-track'), child: track),
          ],
        ),
      ),
    );
  }

  static const _handleWidth = 4.0;
  static const _handleHeight = 24.0;

  /// The handle's distance in from the fill's end and the track's ends.
  static const _handleInset = 6.0;
}
