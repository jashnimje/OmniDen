/// Layers: every item on the bench as a list, the board, the breadboard,
/// each part and each wire under the net it is on, with what each row can
/// do: select and frame it, hide it, lock it, turn it off, rename,
/// duplicate or delete it, change its drawing order and group it. Every
/// action is an edit with an undo, the same one `omni sim` sends.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_sim/omniden_sim.dart';

import '../../api/sim_calls.dart';
import '../design/design.dart';
import '../simulator/part_names.dart';
import 'workbench_controller.dart';

/// More items than this and the list gets a search box.
const layersSearchFrom = 8;

class LayersPanel extends StatefulWidget {
  const LayersPanel({
    super.key,
    required this.controller,
    required this.onClose,
    required this.onAddPart,
    required this.onAddWire,
    required this.onFrame,
    this.onDeleted,
  });

  final WorkbenchController controller;
  final VoidCallback onClose;
  final VoidCallback onAddPart;
  final VoidCallback onAddWire;

  /// Brings item [id] into view on the bench.
  final void Function(String id) onFrame;

  /// Says what was deleted, with Undo.
  final void Function(String what)? onDeleted;

  @override
  State<LayersPanel> createState() => _LayersPanelState();
}

/// One wire's net, as the panel names it.
String netWords(BenchDoc doc, BenchWire w) {
  if (w.layer.disabled) return 'Turned off';
  final pins = doc.pinsJoinedTo(w.from);
  final board = doc.boardSpec;
  final rails = [
    for (final p in pins)
      if (p.isBoard && board.resolve(p.pin)?.rail != null) p.pin,
  ];
  if (rails.isNotEmpty) return rails.first;
  String part(PinRef p) {
    final b = doc.part(p.owner);
    return partName(p.owner, kind: b?.kind, label: b?.label);
  }

  final gpio = pins.where((p) => p.isBoard).firstOrNull;
  final parts = {
    for (final p in pins)
      if (!p.isBoard) part(p),
  }.toList();
  if (gpio != null) {
    return parts.isEmpty ? gpio.pin : '${gpio.pin} to ${parts.first}';
  }
  return switch (parts) {
    [] => 'Not joined yet',
    [final a] => a,
    [final a, final b, ...] => '$a to $b',
  };
}

class _LayersPanelState extends State<LayersPanel> {
  var _query = '';

  WorkbenchController get _c => widget.controller;

  String _name(String id) {
    final d = _c.doc!;
    if (id == 'board') return workbenchBoardName(d);
    if (id == 'breadboard') return 'Breadboard';
    if (d.part(id) case final p?) {
      return partName(p.id, kind: p.kind, label: p.label);
    }
    final w = d.wire(id);
    if (w == null) return id;
    return w.label ?? 'Wire from ${endName(w.from, d)} to ${endName(w.to, d)}';
  }

  bool _matches(String id) =>
      _query.isEmpty || _name(id).toLowerCase().contains(_query.toLowerCase());

  /// [id] with the rest of its group, which act together.
  List<String> _with(String id) => _c.membersOf(id);

  Future<void> _toggle(String command, String id) =>
      _c.layer(command, _with(id));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final d = _c.doc;
      if (d == null) return const SizedBox.shrink();
      final palette = OmniPalette.of(context);
      final count = 1 + d.parts.length + d.wires.length;
      final nets = <String, List<BenchWire>>{};
      for (final w in d.wires) {
        nets.putIfAbsent(netWords(d, w), () => []).add(w);
      }
      final groups = {
        for (final p in d.parts) ?p.layer.group,
        for (final w in d.wires) ?w.layer.group,
      }.toList()..sort();
      return ColoredBox(
        key: const ValueKey('workbench-layers'),
        color: palette.sheet,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: OmniInset.card.copyWith(bottom: 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Layers',
                      style: OmniText.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _bulk(d),
                  OmniIconAction(
                    key: const ValueKey('layers-close'),
                    icon: Symbols.close_rounded,
                    label: 'Close Layers',
                    onPressed: widget.onClose,
                  ),
                ],
              ),
            ),
            // A bench holds tens of items, not thousands, so the list is
            // built whole and any row can be scrolled to.
            Expanded(
              child: SingleChildScrollView(
                padding: OmniInset.card,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (count > layersSearchFrom) ...[
                      OmniSearchField(
                        hint: 'Find a part or a wire',
                        fieldKey: const ValueKey('layers-search'),
                        onChanged: (q) => setState(() => _query = q.trim()),
                      ),
                      const SizedBox(height: OmniGap.item),
                    ],
                    _section('Parts', [
                      if (d.parts.isEmpty)
                        const OmniListRow(
                          title: 'No parts yet',
                          subtitle: 'Add a part to put it on the bench',
                          divider: false,
                        ),
                    ]),
                    if (d.parts.isNotEmpty)
                      _ordered(d, [
                        for (final p in d.parts.reversed)
                          if (_matches(p.id)) p.id,
                      ], parts: true),
                    for (final MapEntry(key: net, value: ws) in nets.entries)
                      if (ws.where((w) => _matches(w.id)).toList()
                          case final shown when shown.isNotEmpty) ...[
                        OmniSectionHeader('Wires: $net'),
                        _ordered(d, [
                          for (final w in shown.reversed) w.id,
                        ], parts: false),
                      ],
                    _section('The bench', [
                      if (_matches('board')) _row(d, 'board'),
                      if (d.bb.present && _matches('breadboard'))
                        _row(d, 'breadboard'),
                    ]),
                    if (groups.isNotEmpty)
                      _section('Groups', [
                        for (final g in groups) _group(d, g),
                      ]),
                    const SizedBox(height: OmniGap.item),
                    OmniListGroup(
                      children: [
                        OmniListRow(
                          key: const ValueKey('layers-add-part'),
                          icon: Symbols.add_circle_rounded,
                          title: 'Add a part',
                          chevron: true,
                          onTap: widget.onAddPart,
                        ),
                        OmniListRow(
                          key: const ValueKey('layers-add-wire'),
                          icon: Symbols.cable_rounded,
                          title: 'Add a wire',
                          subtitle: 'Turns the Wire tool on',
                          divider: false,
                          onTap: widget.onAddWire,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _section(String title, List<Widget> rows) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OmniSectionHeader(title),
      if (rows.isNotEmpty) OmniListGroup(children: rows),
    ],
  );

  /// Show all, hide the wires, unlock all and turn everything on, one tap
  /// away so the list itself stays in front.
  Widget _bulk(BenchDoc d) {
    final all = [
      'board',
      if (d.bb.present) 'breadboard',
      ...d.parts.map((p) => p.id),
      ...d.wires.map((w) => w.id),
    ];
    List<String> having(bool Function(Layering l) ok) => [
      for (final id in all)
        if (ok(d.layerOf(id)!)) id,
    ];
    final actions = [
      ('show-all', 'Show all', SimCalls.unhide, having((l) => l.hidden)),
      (
        'hide-wires',
        'Hide wires',
        SimCalls.hide,
        [
          for (final w in d.wires)
            if (!w.layer.hidden) w.id,
        ],
      ),
      ('unlock-all', 'Unlock all', SimCalls.unlock, having((l) => l.locked)),
      ('enable-all', 'Turn all on', SimCalls.enable, having((l) => l.disabled)),
    ];
    return PopupMenuButton<String>(
      key: const ValueKey('layers-all'),
      tooltip: 'For everything',
      icon: const Icon(Symbols.select_all_rounded),
      onSelected: (key) {
        final (_, _, command, ids) = actions.firstWhere((a) => a.$1 == key);
        unawaited(_c.layer(command, ids));
      },
      itemBuilder: (_) => [
        for (final (key, label, _, ids) in actions)
          PopupMenuItem(
            key: ValueKey('layers-$key'),
            value: key,
            enabled: ids.isNotEmpty,
            child: Text(label),
          ),
      ],
    );
  }

  /// Rows a drag reorders, top drawn on top; the drawing order is the
  /// reverse of the list, so the item on top of the list is in front.
  Widget _ordered(BenchDoc d, List<String> ids, {required bool parts}) {
    final canDrag = _query.isEmpty;
    return Container(
      decoration: BoxDecoration(
        color: OmniPalette.of(context).card,
        borderRadius: BorderRadius.circular(OmniRadii.card),
      ),
      clipBehavior: Clip.antiAlias,
      child: ReorderableListView(
        key: ValueKey('layers-order-${parts ? 'parts' : ids.first}'),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        onReorderItem: (from, to) {
          if (to == from) return;
          // The row now at [to] is where the moved one goes, in the
          // document's own order.
          final list = parts
              ? [for (final p in d.parts) p.id]
              : [for (final w in d.wires) w.id];
          final target = list.indexOf(ids[to]);
          unawaited(_c.order(ids[from], target));
        },
        children: [
          for (final (i, id) in ids.indexed)
            KeyedSubtree(
              key: ValueKey('layers-row-$id'),
              child: _row(
                d,
                id,
                divider: i < ids.length - 1,
                handle: canDrag
                    ? ReorderableDragStartListener(
                        index: i,
                        child: Semantics(
                          label: 'Drag to change where ${_name(id)} is drawn',
                          child: const SizedBox(
                            width: OmniTarget.min,
                            height: OmniTarget.min,
                            child: Icon(Symbols.drag_indicator_rounded),
                          ),
                        ),
                      )
                    : null,
              ),
            ),
        ],
      ),
    );
  }

  String? _state(Layering l) {
    final words = [
      if (l.disabled) 'Turned off',
      if (l.hidden) 'Hidden',
      if (l.locked) 'Locked',
      if (l.group case final g?) 'In $g',
    ];
    return words.isEmpty ? null : words.join(', ');
  }

  bool _selected(String id) =>
      _c.selected.contains(id) || _c.selectedWire == id;

  Widget _row(BenchDoc d, String id, {bool divider = true, Widget? handle}) {
    final l = d.layerOf(id)!;
    final isWire = d.wire(id) != null;
    final icon = switch (id) {
      'board' => Symbols.developer_board_rounded,
      'breadboard' => Symbols.grid_on_rounded,
      _ when isWire => Symbols.cable_rounded,
      _ => Symbols.memory_rounded,
    };
    return OmniListRow(
      key: ValueKey('layers-item-$id'),
      icon: handle == null ? icon : null,
      leading: handle,
      title: _name(id),
      subtitle: _state(l),
      selected: _selected(id),
      divider: divider,
      onTap: () {
        if (isWire) {
          _c.selectWire(id);
        } else {
          _c.select(id);
        }
        widget.onFrame(id);
      },
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OmniIconAction(
            key: ValueKey('layers-hide-$id'),
            icon: l.hidden
                ? Symbols.visibility_off_rounded
                : Symbols.visibility_rounded,
            label: l.hidden ? 'Show ${_name(id)}' : 'Hide ${_name(id)}',
            selected: l.hidden,
            onPressed: () => unawaited(
              _toggle(l.hidden ? SimCalls.unhide : SimCalls.hide, id),
            ),
          ),
          OmniIconAction(
            key: ValueKey('layers-lock-$id'),
            icon: l.locked ? Symbols.lock_rounded : Symbols.lock_open_rounded,
            label: l.locked ? 'Unlock ${_name(id)}' : 'Lock ${_name(id)}',
            selected: l.locked,
            onPressed: () => unawaited(
              _toggle(l.locked ? SimCalls.unlock : SimCalls.lock, id),
            ),
          ),
          if (id != 'board' && id != 'breadboard') _more(d, id, l),
        ],
      ),
    );
  }

  Widget _more(BenchDoc d, String id, Layering l) {
    final isPart = d.part(id) != null;
    final others = [
      for (final s in [..._c.selected, ?_c.selectedWire])
        if (s != id && s != 'board') s,
    ];
    return PopupMenuButton<String>(
      key: ValueKey('layers-more-$id'),
      tooltip: 'More for ${_name(id)}',
      icon: const Icon(OmniIcons.more),
      onSelected: (v) => unawaited(_act(v, id, others)),
      itemBuilder: (_) => [
        PopupMenuItem(
          key: ValueKey('layers-${l.disabled ? 'enable' : 'disable'}-$id'),
          value: l.disabled ? 'enable' : 'disable',
          child: Text(l.disabled ? 'Turn on' : 'Turn off'),
        ),
        PopupMenuItem(
          key: ValueKey('layers-rename-$id'),
          value: 'rename',
          child: const Text('Rename'),
        ),
        if (isPart)
          PopupMenuItem(
            key: ValueKey('layers-duplicate-$id'),
            value: 'duplicate',
            child: const Text('Duplicate'),
          ),
        PopupMenuItem(
          key: ValueKey('layers-front-$id'),
          value: 'front',
          child: const Text('Bring to front'),
        ),
        PopupMenuItem(
          key: ValueKey('layers-back-$id'),
          value: 'back',
          child: const Text('Send to back'),
        ),
        if (l.group != null)
          PopupMenuItem(
            key: ValueKey('layers-ungroup-$id'),
            value: 'ungroup',
            child: Text('Take out of ${l.group}'),
          )
        else if (others.isNotEmpty)
          PopupMenuItem(
            key: ValueKey('layers-group-$id'),
            value: 'group',
            child: const Text('Group with the selection'),
          ),
        PopupMenuItem(
          key: ValueKey('layers-delete-$id'),
          value: 'delete',
          child: const Text('Delete'),
        ),
      ],
    );
  }

  Future<void> _act(String action, String id, List<String> others) async {
    final d = _c.doc;
    if (d == null) return;
    final name = _name(id);
    switch (action) {
      case 'enable':
        await _toggle(SimCalls.enable, id);
      case 'disable':
        await _toggle(SimCalls.disable, id);
      case 'rename':
        final current = d.part(id)?.label ?? d.wire(id)?.label ?? '';
        final to = await showPromptSheet(
          context,
          title: 'Rename $name',
          label: 'Name',
          initial: current,
          allowEmpty: true,
        );
        if (to != null) await _c.renameItem(id, to.trim());
      case 'duplicate':
        _c.select(id);
        await _c.duplicateSelection();
      case 'front' || 'back':
        await _c.order(id, action);
      case 'group':
        await _c.group([id, ...others]);
      case 'ungroup':
        await _c.ungroup([id]);
      case 'delete':
        final isWire = d.wire(id) != null;
        if (isWire) {
          _c.selectWire(id);
        } else {
          _c.select(id);
        }
        if (await _c.deleteSelection()) widget.onDeleted?.call(name);
    }
  }

  Widget _group(BenchDoc d, String g) {
    final members = d.groupMembers(g);
    final layers = [for (final m in members) d.layerOf(m)!];
    final hidden = layers.every((l) => l.hidden);
    final locked = layers.every((l) => l.locked);
    final off = layers.every((l) => l.disabled);
    return OmniListRow(
      key: ValueKey('layers-group-row-$g'),
      icon: Symbols.workspaces_rounded,
      title: g,
      subtitle: [for (final m in members) _name(m)].join(', '),
      onTap: () {
        _c.selectAll([
          for (final m in members)
            if (d.part(m) != null) m,
        ]);
        widget.onFrame(members.first);
      },
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OmniIconAction(
            key: ValueKey('layers-hide-$g'),
            icon: hidden
                ? Symbols.visibility_off_rounded
                : Symbols.visibility_rounded,
            label: hidden ? 'Show $g' : 'Hide $g',
            selected: hidden,
            onPressed: () => unawaited(
              _c.layer(hidden ? SimCalls.unhide : SimCalls.hide, [g]),
            ),
          ),
          OmniIconAction(
            key: ValueKey('layers-lock-$g'),
            icon: locked ? Symbols.lock_rounded : Symbols.lock_open_rounded,
            label: locked ? 'Unlock $g' : 'Lock $g',
            selected: locked,
            onPressed: () => unawaited(
              _c.layer(locked ? SimCalls.unlock : SimCalls.lock, [g]),
            ),
          ),
          PopupMenuButton<String>(
            key: ValueKey('layers-more-$g'),
            tooltip: 'More for $g',
            icon: const Icon(OmniIcons.more),
            onSelected: (v) => unawaited(switch (v) {
              'off' => _c.layer(SimCalls.disable, [g]),
              'on' => _c.layer(SimCalls.enable, [g]),
              _ => _c.ungroup([g]),
            }),
            itemBuilder: (_) => [
              PopupMenuItem(
                key: ValueKey('layers-${off ? 'enable' : 'disable'}-$g'),
                value: off ? 'on' : 'off',
                child: Text(off ? 'Turn on' : 'Turn off'),
              ),
              PopupMenuItem(
                key: ValueKey('layers-ungroup-$g'),
                value: 'ungroup',
                child: const Text('Ungroup'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What the board is called in the list: "Uno board".
String workbenchBoardName(BenchDoc d) => '${d.boardSpec.name} board';
