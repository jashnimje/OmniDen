/// Wiring without dragging or aiming: pick a pin from a list, then pick
/// where the wire goes from a list of the pins and free holes, and hear
/// the result in the circuit description the simulator speaks.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omniden_catalog/omniden_catalog.dart' show MakerCap, PinCap;
import 'package:omniden_sim/omniden_sim.dart';

import '../../api/catalog_calls.dart';
import '../../state/maker_support.dart';
import '../design/design.dart';
import '../simulator/circuit_view.dart' show describeCircuit;
import '../simulator/part_names.dart';
import 'workbench_controller.dart';

Future<void> showAccessibleWiring(
  BuildContext context,
  WorkbenchController c,
) async {
  final pins = [
    for (final t in c.wireTargets())
      if (t.$1 is! HoleEnd) t,
  ];
  final from = await _pick(
    context,
    title: 'Wire from',
    subtitle: 'Pick the pin the wire starts at',
    options: pins,
    key: 'workbench-a11y-from',
    c: c,
  );
  if (from == null || !context.mounted) return;
  final to = await _pick(
    context,
    title: 'Wire ${_name(pins, from)} to',
    subtitle: 'Pick a pin or a free hole',
    options: c.wireTargets(except: from),
    key: 'workbench-a11y-to',
    c: c,
  );
  if (to == null || !context.mounted) return;
  c.startWire(from);
  final ok = await c.finishWire(to);
  if (!ok || !context.mounted) return;
  final net = c.doc?.netOf(to) ?? c.doc?.netOf(from);
  final joined = net == null || net.pins.length < 2
      ? ''
      : ' It joins ${[for (final p in net.pins) pinRefName(p, doc: c.doc)].join(', ')}.';
  final sim = c.sim;
  final described = sim != null && sim.load.ok
      ? ' ${describeCircuit(sim, breadboard: true)}'
      : '';
  final wired = 'Wired ${endName(from, c.doc)} to ${endName(to, c.doc)}.';
  final text = '$wired$joined$described';
  unawaited(
    SemanticsService.sendAnnouncement(
      View.of(context),
      text,
      TextDirection.ltr,
    ),
  );
  showMessageText(context, wired);
}

void showMessageText(BuildContext context, String text) =>
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(text, key: const ValueKey('workbench-wired'))),
    );

String _name(List<(WireEnd, String)> options, WireEnd e) =>
    options.where((o) => o.$1 == e).firstOrNull?.$2 ?? e.text;

Future<WireEnd?> _pick(
  BuildContext context, {
  required String title,
  required String subtitle,
  required List<(WireEnd, String)> options,
  required String key,
  required WorkbenchController c,
}) => showOmniSheet<WireEnd>(
  context,
  builder: (context) => WirePickList(
    key: ValueKey(key),
    title: title,
    subtitle: subtitle,
    options: options,
    board: c.doc?.boardSpec.id,
    gpioOf: (pin) => c.doc?.boardSpec.resolve(pin)?.gpio,
  ),
);

/// The pin features the list narrows the board's pins to, each with the
/// maker capability that says whether the board has it at all.
const _features = [
  (PinCap.analog, MakerCap.adc, 'Analog'),
  (PinCap.pwm, MakerCap.pwm, 'PWM'),
  (PinCap.touch, MakerCap.touch, 'Touch'),
  (PinCap.dac, MakerCap.dac, 'DAC'),
];

/// How a pin's row names what it can do.
String _pinWord(PinCap c) => switch (c) {
  PinCap.pwm => 'PWM',
  PinCap.dac => 'DAC',
  _ => c.wire,
};

/// The searchable list of pins and holes. A breadboard has hundreds of
/// holes, so the rows are built lazily, only those in view, and each
/// label is lower-cased once rather than on every keystroke.
///
/// Each board pin says what it can do, as the engine answers for the
/// board, and a feature picked above the list (analog, PWM, touch, DAC)
/// keeps the board's pins, greying the ones that cannot do it with the
/// reason. A feature the whole board lacks is greyed with the board's
/// reason, so a pin is offered only for what its board can do.
@visibleForTesting
class WirePickList extends ConsumerStatefulWidget {
  const WirePickList({
    super.key,
    required this.title,
    required this.subtitle,
    required this.options,
    this.board,
    this.gpioOf,
  });

  final String title;
  final String subtitle;
  final List<(WireEnd, String)> options;

  /// The board's catalogue id, for what its pins can do.
  final String? board;

  /// The GPIO behind a board pin's name (`D9` on an Uno is 9), or null for
  /// a supply pin.
  final int? Function(String pin)? gpioOf;

  @override
  ConsumerState<WirePickList> createState() => _WirePickListState();
}

class _WirePickListState extends ConsumerState<WirePickList> {
  final _search = TextEditingController();
  late final _lower = [for (final o in widget.options) o.$2.toLowerCase()];
  late var _shown = widget.options;
  PinCap? _feature;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _filter(String text) {
    final q = text.toLowerCase().trim();
    setState(
      () => _shown = q.isEmpty
          ? widget.options
          : [
              for (var i = 0; i < _lower.length; i++)
                if (_lower[i].contains(q)) widget.options[i],
            ],
    );
  }

  int? _gpio(WireEnd end) =>
      end is BoardEnd ? widget.gpioOf?.call(end.pin) : null;

  @override
  Widget build(BuildContext context) {
    final board = widget.board;
    final boardSupport = board == null
        ? SupportView.unknown
        : supportOf(ref, (board: board, target: null));
    final pins = board == null
        ? PinSupportView.unknown
        : ref.watch(pinSupportProvider(board)).value ?? PinSupportView.unknown;
    final feature = _feature;
    final shown = feature == null
        ? _shown
        : [
            for (final o in _shown)
              if (_gpio(o.$1) != null) o,
          ];
    return OmniSheet(
      title: widget.title,
      subtitle: widget.subtitle,
      pinned: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          OmniSearchField(
            fieldKey: const ValueKey('workbench-a11y-search'),
            controller: _search,
            hint: 'Search, such as anode, D9 or e12',
            onChanged: _filter,
          ),
          if (board != null)
            OmniChipRow(
              children: [
                OmniFilterChip(
                  key: const ValueKey('workbench-a11y-cap-any'),
                  label: 'Any pin',
                  selected: feature == null,
                  onTap: () => setState(() => _feature = null),
                ),
                for (final (pin, maker, label) in _features)
                  OmniFilterChip(
                    key: ValueKey('workbench-a11y-cap-${pin.wire}'),
                    label: label,
                    selected: feature == pin,
                    why: boardSupport.whyNot(maker),
                    onTap: boardSupport.can(maker)
                        ? () => setState(() => _feature = pin)
                        : null,
                  ),
              ],
            ),
        ],
      ),
      body: ListView.builder(
        key: const ValueKey('workbench-a11y-list'),
        padding: EdgeInsets.only(bottom: OmniSheet.bottomPadding(context)),
        itemCount: shown.length,
        itemBuilder: (context, i) {
          final (end, label) = shown[i];
          final gpio = _gpio(end);
          final why = gpio == null || feature == null
              ? null
              : pins.whyNot(gpio, feature);
          final does = gpio == null
              ? const <String>[]
              : [
                  for (final c in pickerPinCaps)
                    if (pins.pins[gpio]?[c.wire]?.ok == true) _pinWord(c),
                ];
          return OmniWhyNot(
            why: why,
            child: OmniListRow(
              key: ValueKey('workbench-a11y-${end.text}'),
              title: label,
              subtitle: does.isEmpty ? null : does.join(', '),
              divider: false,
              enabled: why == null,
              onTap: why == null ? () => Navigator.of(context).pop(end) : null,
            ),
          );
        },
      ),
    );
  }
}
