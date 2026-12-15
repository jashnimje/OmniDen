/// Wiring without dragging or aiming: pick a pin from a list, then pick
/// where the wire goes from a list of the pins and free holes, and hear
/// the result in the circuit description the simulator speaks.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:omniden_sim/omniden_sim.dart';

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
  );
  if (from == null || !context.mounted) return;
  final to = await _pick(
    context,
    title: 'Wire ${_name(pins, from)} to',
    subtitle: 'Pick a pin or a free hole',
    options: c.wireTargets(except: from),
    key: 'workbench-a11y-to',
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
}) => showOmniSheet<WireEnd>(
  context,
  builder: (context) => WirePickList(
    key: ValueKey(key),
    title: title,
    subtitle: subtitle,
    options: options,
  ),
);

/// The searchable list of pins and holes. A breadboard has hundreds of
/// holes, so the rows are built lazily, only those in view, and each
/// label is lower-cased once rather than on every keystroke.
@visibleForTesting
class WirePickList extends StatefulWidget {
  const WirePickList({
    super.key,
    required this.title,
    required this.subtitle,
    required this.options,
  });

  final String title;
  final String subtitle;
  final List<(WireEnd, String)> options;

  @override
  State<WirePickList> createState() => _WirePickListState();
}

class _WirePickListState extends State<WirePickList> {
  final _search = TextEditingController();
  late final _lower = [for (final o in widget.options) o.$2.toLowerCase()];
  late var _shown = widget.options;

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

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    return OmniSheet(
      title: widget.title,
      subtitle: widget.subtitle,
      pinned: OmniSearchField(
        fieldKey: const ValueKey('workbench-a11y-search'),
        controller: _search,
        hint: 'Search, such as anode, D9 or e12',
        onChanged: _filter,
      ),
      body: ListView.builder(
        key: const ValueKey('workbench-a11y-list'),
        padding: EdgeInsets.only(bottom: OmniSheet.bottomPadding(context)),
        itemCount: shown.length,
        itemBuilder: (context, i) {
          final (end, label) = shown[i];
          return OmniListRow(
            key: ValueKey('workbench-a11y-${end.text}'),
            title: label,
            divider: false,
            onTap: () => Navigator.of(context).pop(end),
          );
        },
      ),
    );
  }
}
