/// A part's properties to edit: numbers typed as parts are marked (4k7,
/// 100n), with a slider and times-ten and divide-by-ten, choices and
/// switches, and the label. They take effect in a run at once.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_sim/omniden_sim.dart';

import '../design/design.dart';
import 'workbench_controller.dart';
import '../simulator/part_names.dart';

/// Opens the properties of [part].
Future<void> showPartProps(
  BuildContext context,
  WorkbenchController c,
  String part,
) => showOmniSheet<void>(
  context,
  builder: (_) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final p = c.doc?.part(part);
      if (p == null) return const SizedBox.shrink();
      return OmniSheet(
        key: const ValueKey('workbench-props'),
        title: partName(p.id, kind: p.kind, label: p.label),
        subtitle: p.partKind.name,
        children: [
          _LabelField(c: c, part: p),
          for (final def in p.partKind.props)
            switch (def.type) {
              PropType.number || PropType.integer => NumberProp(
                key: ValueKey('workbench-prop-${def.name}'),
                def: def,
                value: (p.props[def.name] ?? def.defaultValue) as num?,
                onChanged: (v) => c.setProp(
                  p.id,
                  def.name,
                  def.type == PropType.integer && v != null ? v.round() : v,
                ),
              ),
              PropType.choice => _ChoiceProp(
                key: ValueKey('workbench-prop-${def.name}'),
                def: def,
                value: '${p.props[def.name] ?? def.defaultValue}',
                onChanged: (v) => c.setProp(p.id, def.name, v),
              ),
              PropType.boolean => SwitchListTile(
                key: ValueKey('workbench-prop-${def.name}'),
                title: Text(_title(def.name)),
                subtitle: def.help == null ? null : Text(def.help!),
                value: (p.props[def.name] ?? def.defaultValue) == true,
                onChanged: (v) => c.setProp(p.id, def.name, v),
              ),
              PropType.text => const SizedBox.shrink(),
            },
          if (c.error case final e?)
            Padding(
              padding: const EdgeInsets.only(top: OmniGap.item),
              child: OmniBanner.warning(e),
            ),
        ],
      );
    },
  ),
);

String _title(String name) {
  final t = _words(name);
  return t[0].toUpperCase() + t.substring(1);
}

/// A property's name as words: "max_ma" reads "max ma".
String _words(String name) => name.replaceAll('_', ' ');

class _LabelField extends StatefulWidget {
  const _LabelField({required this.c, required this.part});

  final WorkbenchController c;
  final BenchPart part;

  @override
  State<_LabelField> createState() => _LabelFieldState();
}

class _LabelFieldState extends State<_LabelField> {
  late final _text = TextEditingController(text: widget.part.label ?? '');

  /// Saves the label when it changed. A label typed without Enter is kept
  /// too, when the field loses focus or the sheet closes.
  void _commit() {
    final v = _text.text.trim();
    final label = v.isEmpty ? null : v;
    if (label == widget.part.label) return;
    unawaited(widget.c.setProp(widget.part.id, 'label', label));
  }

  @override
  void dispose() {
    _commit();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: OmniGap.field),
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (has) {
        if (!has) _commit();
      },
      child: OmniTextField(
        label: 'Label',
        fieldKey: const ValueKey('workbench-prop-label'),
        controller: _text,
        onSubmitted: (_) => _commit(),
      ),
    ),
  );
}

/// One number: typed with SI prefixes, a slider, and x10 and /10.
class NumberProp extends StatefulWidget {
  const NumberProp({
    super.key,
    required this.def,
    required this.value,
    required this.onChanged,
  });

  final PropDef def;
  final num? value;
  final ValueChanged<num?> onChanged;

  @override
  State<NumberProp> createState() => _NumberPropState();
}

class _NumberPropState extends State<NumberProp> {
  late final _text = TextEditingController(text: _shown(widget.value));
  String? _why;
  double? _sliding;

  String _shown(num? v) => v == null ? '' : formatSi(v);

  @override
  void didUpdateWidget(NumberProp old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && _sliding == null) {
      _text.text = _shown(widget.value);
    }
  }

  /// A value typed without Enter, kept as the sheet closes.
  @override
  void dispose() {
    final v = parseSi(_text.text);
    if (_text.text != _shown(widget.value) &&
        v != null &&
        widget.def.check(widget.def.type == PropType.integer ? v.round() : v) ==
            null) {
      widget.onChanged(v);
    }
    _text.dispose();
    super.dispose();
  }

  num get _min => widget.def.min ?? 0;
  num get _max => widget.def.max ?? 1e6;

  void _commit(num? v) {
    if (v == null) {
      setState(() => _why = 'Type a value such as 4k7, 220 or 100n.');
      return;
    }
    final why = widget.def.check(
      widget.def.type == PropType.integer ? v.round() : v,
    );
    if (why != null) {
      setState(() => _why = '${_title(widget.def.name)} $why.');
      return;
    }
    setState(() => _why = null);
    _text.text = _shown(v);
    widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    final def = widget.def;
    final v = widget.value ?? _min;
    final palette = OmniPalette.of(context);
    final position = _sliding ?? sliderPosition(v, _min, _max);
    return Padding(
      padding: const EdgeInsets.only(bottom: OmniGap.field),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: (has) {
              if (!has && _text.text != _shown(widget.value)) {
                _commit(parseSi(_text.text));
              }
            },
            child: OmniTextField(
              label: _title(def.name),
              fieldKey: ValueKey('workbench-prop-${def.name}-text'),
              controller: _text,
              unit: def.unit,
              helper: def.help,
              error: _why,
              onSubmitted: (t) => _commit(parseSi(t)),
              // Times ten and divide by ten sit in the field, by the value.
              action: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OmniIconAction(
                    key: ValueKey('workbench-prop-${def.name}-down'),
                    icon: Symbols.keyboard_double_arrow_down_rounded,
                    label: 'Divide ${_words(def.name)} by ten',
                    onPressed: () =>
                        _commit(scaleValue(v, 0.1, min: _min, max: _max)),
                  ),
                  OmniIconAction(
                    key: ValueKey('workbench-prop-${def.name}-up'),
                    icon: Symbols.keyboard_double_arrow_up_rounded,
                    label: 'Multiply ${_words(def.name)} by ten',
                    onPressed: () =>
                        _commit(scaleValue(v, 10, min: _min, max: _max)),
                  ),
                ],
              ),
            ),
          ),
          Slider(
            key: ValueKey('workbench-prop-${def.name}-slider'),
            value: position.clamp(0, 1),
            activeColor: palette.accent,
            label: formatSi(sliderValue(position, _min, _max), def.unit),
            semanticFormatterCallback: (t) =>
                formatSi(sliderValue(t, _min, _max), def.unit),
            onChanged: (t) => setState(() {
              _sliding = t;
              _text.text = _shown(sliderValue(t, _min, _max));
            }),
            onChangeEnd: (t) {
              _sliding = null;
              _commit(sliderValue(t, _min, _max));
            },
          ),
        ],
      ),
    );
  }
}

class _ChoiceProp extends StatelessWidget {
  const _ChoiceProp({
    super.key,
    required this.def,
    required this.value,
    required this.onChanged,
  });

  final PropDef def;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: OmniGap.field),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_title(def.name), style: OmniText.label),
        const SizedBox(height: OmniGap.inline),
        Wrap(
          spacing: OmniSpace.sm,
          runSpacing: OmniSpace.sm,
          children: [
            for (final choice in def.choices)
              ChoiceChip(
                key: ValueKey('workbench-prop-${def.name}-$choice'),
                label: Text(choice),
                selected: choice == value,
                onSelected: (_) => onChanged(choice),
              ),
          ],
        ),
      ],
    ),
  );
}
