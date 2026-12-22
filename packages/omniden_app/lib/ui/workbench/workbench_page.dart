/// The workbench: a circuit to build and run, as a full-screen tool. The
/// bench fills the screen under undo and redo, with one bar at the bottom
/// for what is being done (running, a selection, a wire being drawn), the
/// parts library, and the serial monitor, plotter, logic view and meter of
/// the simulator. Every edit is saved as it is made.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_sim/omniden_sim.dart';

import '../../state/providers.dart';
import '../design/canvas/sim_colors.dart';
import '../design/design.dart';
import '../simulator/logic_view.dart';
import '../simulator/part_names.dart';
import '../simulator/sim_controller.dart';
import '../simulator/sim_host.dart';
import '../simulator/sim_network.dart';
import '../simulator/sim_panels.dart';
import '../simulator/simulator_page.dart' show SimMeter, SimSerialPanel;
import '../tools/plotter.dart';
import 'accessible_wiring.dart';
import 'bench_code.dart';
import 'diagram_sheet.dart';
import 'layers_panel.dart';
import 'part_library.dart';
import 'part_props.dart';
import 'program_sheet.dart';
import 'workbench_canvas.dart';
import 'workbench_controller.dart';
import 'workbench_list_page.dart' show workbenchBoards, workbenchTitle;
import '../projects/make_project_entry.dart';

/// Where the workbench's simulator runs: a session in the engine the app
/// reaches. Tests use [LocalSimHost.new].
final workbenchSimHostProvider = Provider<SimHostFactory>(
  (ref) =>
      (source) => SessionSimHost(ref.read(engineConnectionProvider), source),
);

/// What the panel beside or under the bench shows.
enum BenchPanel { none, parts, tools, layers }

enum _Tool { serial, plotter, logic, meter, network }

/// Builds the code pane beside the bench. The code pane is phase W2: it
/// edits the circuit's sketch and hands it to [WorkbenchController] as its
/// program. Null here, so the bench has the whole screen.
typedef CodePaneBuilder = Widget Function(
  BuildContext context,
  WorkbenchController controller,
);

class WorkbenchPage extends ConsumerStatefulWidget {
  const WorkbenchPage({super.key, required this.id, this.codePane});

  /// The circuit, as the engine keeps it.
  final String id;

  /// The code pane, from phase W2.
  final CodePaneBuilder? codePane;

  @override
  ConsumerState<WorkbenchPage> createState() => _WorkbenchPageState();
}

class _WorkbenchPageState extends ConsumerState<WorkbenchPage> {
  /// How much of a phone's height a panel under the bench takes.
  static const _panelShare = 0.42;

  /// The bench's height from which it has room for the problem banner and
  /// the tool hint as well as the drawing.
  static const _roomyBench = 420.0;

  late final WorkbenchController _c = WorkbenchController(
    client: ref.read(engineClientProvider),
    id: widget.id,
    host: ref.read(workbenchSimHostProvider),
  );
  final _canvas = GlobalKey<WorkbenchCanvasState>();
  final _focus = FocusNode(debugLabel: 'workbench');
  var _panel = BenchPanel.none;
  var _tool = _Tool.serial;

  @override
  void initState() {
    super.initState();
    unawaited(_c.open());
    _c.addListener(_changed);
  }

  String? _shownError;

  void _changed() {
    final e = _c.error;
    if (e != null && e != _shownError && mounted) {
      _shownError = e;
      showMessage(e);
    }
    if (e == null) _shownError = null;
  }

  @override
  void dispose() {
    _c.removeListener(_changed);
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Opens [p] beside the bench. Leaving the tools turns the meter off, so
  /// no net stays lit with no meter in view.
  void _setPanel(BenchPanel p) {
    setState(() => _panel = p);
    if (p != BenchPanel.tools) _c.sim?.setProbe(null);
  }

  void _announce(String text) => SemanticsService.sendAnnouncement(
    View.of(context),
    text,
    TextDirection.ltr,
  );

  Future<void> _place(String kind, [GridPoint? at]) async {
    final where = at ?? _canvas.currentState?.viewCentre ?? GridPoint.zero;
    if (await _c.place(kind, where)) {
      _announce('${partKindById[kind]?.name ?? kind} placed and selected.');
    }
  }

  // -------------------------------------------------------------- menus

  Future<void> _menu(CanvasHit hit, Offset global) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final at = overlay.globalToLocal(global);
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(at.dx, at.dy, 1, 1),
      Offset.zero & overlay.size,
    );
    switch (hit) {
      case PartHit(:final id) || EndHit(end: PinEnd(part: final id)):
        // On a pin, the menu also starts a wire there.
        final pin = switch (hit) {
          EndHit(:final end) => end,
          _ => null,
        };
        final pick = await showMenu<String>(
          context: context,
          position: position,
          items: [
            if (pin != null)
              const PopupMenuItem(
                key: ValueKey('workbench-menu-wire'),
                value: 'wire',
                child: Text('Start a wire here'),
              ),
            for (final (v, label) in [
              ('rotate', 'Rotate'),
              ('flip', 'Flip'),
              ('duplicate', 'Duplicate'),
              ('copy', 'Copy'),
              ('props', 'Properties'),
              ('delete', 'Delete'),
            ])
              PopupMenuItem(
                key: ValueKey('workbench-menu-$v'),
                value: v,
                child: Text(label),
              ),
          ],
        );
        if (pick == 'wire' && pin != null) {
          _c.startWire(pin);
          _announce('Wire from ${endName(pin, _c.doc)}. Tap where it goes.');
          return;
        }
        await _act(pick, part: id);
      case WireHit(:final id, :final at):
        final bends = _c.doc?.wire(id)?.bends ?? const <GridPoint>[];
        final pick = await showMenu<String>(
          context: context,
          position: position,
          items: [
            for (final colour in wireColours)
              PopupMenuItem(
                key: ValueKey('workbench-menu-colour-$colour'),
                value: 'colour:$colour',
                child: Row(
                  children: [
                    _Swatch(colour),
                    const SizedBox(width: OmniGap.inline),
                    Text(colour[0].toUpperCase() + colour.substring(1)),
                  ],
                ),
              ),
            if (at != null)
              const PopupMenuItem(
                key: ValueKey('workbench-menu-bend'),
                value: 'bend',
                child: Text('Add a bend here'),
              ),
            if (bends.isNotEmpty)
              const PopupMenuItem(
                key: ValueKey('workbench-menu-straighten'),
                value: 'straighten',
                child: Text('Take out the bends'),
              ),
            const PopupMenuItem(
              key: ValueKey('workbench-menu-delete'),
              value: 'delete',
              child: Text('Delete'),
            ),
          ],
        );
        if (pick == null) return;
        if (pick.startsWith('colour:')) {
          await _c.colourWire(id, pick.substring(7));
        } else if (pick == 'bend' && at != null) {
          final next = _c.bendsWith(id, at);
          if (next != null && await _c.reroute(id, bends: next)) {
            _announce('Bend added. Drag its handle to move it.');
          }
        } else if (pick == 'straighten') {
          await _c.reroute(id, bends: const []);
        } else {
          await _c.deleteSelection();
        }
      case _:
        break;
    }
  }

  Future<void> _act(String? action, {String? part}) async {
    switch (action) {
      case 'rotate':
        await _c.rotateSelection();
      case 'flip':
        await _c.flipSelection();
      case 'duplicate':
        await _c.duplicateSelection();
      case 'copy':
        if (await _c.copySelection() && mounted) _announce('Copied.');
      case 'paste':
        await _c.paste();
      case 'props':
        final p = part ?? _c.selectedPart?.id;
        if (p != null && mounted) await showPartProps(context, _c, p);
      case 'delete':
        if (await _c.deleteSelection() && mounted) _announce('Deleted.');
      case 'layers':
        _setPanel(BenchPanel.layers);
    }
  }

  /// Undoes the last edit and says what it was, with Redo beside it.
  Future<void> _undo() async {
    final words = await _c.undo();
    if (words == null || !mounted) return;
    // The latest step's words at once, not queued behind the last ones.
    messengerKey.currentState?.hideCurrentSnackBar();
    showMessage(
      'Undid $words.',
      action: 'Redo',
      onAction: () => unawaited(_redo()),
    );
  }

  Future<void> _redo() async {
    final words = await _c.redo();
    if (words == null || !mounted) return;
    messengerKey.currentState?.hideCurrentSnackBar();
    showMessage(
      'Redid $words.',
      action: 'Undo',
      onAction: () => unawaited(_undo()),
    );
  }

  // ---------------------------------------------------------------- keys

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    // Keys typed into a field (the library search, a value) are the
    // field's, never an edit of the bench.
    if (!_focus.hasPrimaryFocus) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final mod = keys.isControlPressed || keys.isMetaPressed;
    final k = e.logicalKey;
    void run(Future<void> f) => unawaited(f);
    if (mod && k == LogicalKeyboardKey.keyZ && keys.isShiftPressed) {
      run(_redo());
    } else if (mod && k == LogicalKeyboardKey.keyZ) {
      run(_undo());
    } else if (mod && k == LogicalKeyboardKey.keyY) {
      run(_redo());
    } else if (!mod && k == LogicalKeyboardKey.keyW) {
      _c.setTool(BenchTool.wire);
    } else if (!mod &&
        (k == LogicalKeyboardKey.keyM || k == LogicalKeyboardKey.keyV)) {
      _c.setTool(BenchTool.move);
    } else if (mod && k == LogicalKeyboardKey.keyC) {
      run(_c.copySelection());
    } else if (mod && k == LogicalKeyboardKey.keyV) {
      run(_c.paste());
    } else if (k == LogicalKeyboardKey.keyR) {
      run(_c.rotateSelection());
    } else if (k == LogicalKeyboardKey.keyD) {
      run(_c.duplicateSelection());
    } else if (k == LogicalKeyboardKey.keyF) {
      run(_c.flipSelection());
    } else if (k == LogicalKeyboardKey.delete ||
        k == LogicalKeyboardKey.backspace) {
      run(_c.deleteSelection());
    } else if (k == LogicalKeyboardKey.escape) {
      // One step back each time: the wire half drawn, then the Wire tool,
      // then the selection.
      if (_c.draft != null) {
        _c.cancelWire();
      } else if (_c.tool == BenchTool.wire) {
        _c.setTool(BenchTool.move);
      } else {
        _c.clearSelection();
      }
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      run(_c.nudge(-1, 0));
    } else if (k == LogicalKeyboardKey.arrowRight) {
      run(_c.nudge(1, 0));
    } else if (k == LogicalKeyboardKey.arrowUp) {
      run(_c.nudge(0, -1));
    } else if (k == LogicalKeyboardKey.arrowDown) {
      run(_c.nudge(0, 1));
    } else if (k == LogicalKeyboardKey.equal ||
        k == LogicalKeyboardKey.add ||
        k == LogicalKeyboardKey.numpadAdd) {
      _canvas.currentState?.zoomBy(1.25);
    } else if (k == LogicalKeyboardKey.minus ||
        k == LogicalKeyboardKey.numpadSubtract) {
      _canvas.currentState?.zoomBy(0.8);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // --------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) => PopScope(
        // Back first cancels a wire being drawn, then closes the parts.
        canPop: _c.draft == null && _panel == BenchPanel.none,
        onPopInvokedWithResult: (popped, _) {
          if (popped) return;
          if (_c.draft != null) {
            _c.cancelWire();
            _announce('Wire cancelled.');
          } else {
            _setPanel(BenchPanel.none);
          }
        },
        child: Focus(
          focusNode: _focus,
          autofocus: true,
          // Only for the keys: a screen reader's touch finds the page's own
          // buttons, not one node the size of the screen.
          includeSemantics: false,
          onKeyEvent: _key,
          child: ToolPage(
            title: _c.name.isEmpty ? workbenchTitle : _c.name,
            actions: [
              OmniIconAction(
                key: const ValueKey('workbench-undo'),
                icon: Symbols.undo_rounded,
                label: 'Undo',
                onPressed: _c.canUndo ? () => unawaited(_undo()) : null,
              ),
              OmniIconAction(
                key: const ValueKey('workbench-redo'),
                icon: Symbols.redo_rounded,
                label: 'Redo',
                onPressed: _c.canRedo ? () => unawaited(_redo()) : null,
              ),
              PopupMenuButton<String>(
                key: const ValueKey('workbench-more'),
                tooltip: 'More',
                icon: const Icon(OmniIcons.more),
                onSelected: (v) => switch (v) {
                  'program' => unawaited(showProgramSheet(context, ref, _c)),
                  'code' => unawaited(editBenchCode(context, _c)),
                  'wire-list' => unawaited(showAccessibleWiring(context, _c)),
                  'rename' => unawaited(_rename()),
                  'board' => unawaited(_chooseBoard()),
                  'connections' => _c.toggleConnections(),
                  'rails' => unawaited(
                    _c.setProp(
                      'board',
                      'rails',
                      _c.doc?.bb.split ?? true ? 'continuous' : 'split',
                    ),
                  ),
                  'fit' => _canvas.currentState?.fit(),
                  'layers' => _setPanel(BenchPanel.layers),
                  'paste' => unawaited(_c.paste()),
                  importCircuitMenu => unawaited(importCircuit(context, ref)),
                  makeProjectMenu => unawaited(
                    makeProjectOf(context, ref, widget.id),
                  ),
                  exportDiagramMenu => unawaited(
                    exportDiagramJson(context, ref, widget.id, _c.name),
                  ),
                  _ => null,
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    key: ValueKey('workbench-more-rename'),
                    value: 'rename',
                    child: Text('Rename'),
                  ),
                  PopupMenuItem(
                    key: const ValueKey('workbench-more-board'),
                    value: 'board',
                    child: Text(
                      'Board: ${workbenchBoards[_c.doc?.board] ?? _c.doc?.board ?? ''}',
                    ),
                  ),
                  PopupMenuItem(
                    key: const ValueKey('workbench-more-connections'),
                    value: 'connections',
                    child: _Toggle('Show connections', on: _c.showConnections),
                  ),
                  // Full boards come both ways, so the bench matches the
                  // learner's own.
                  if (_c.doc?.breadboard == 'full')
                    PopupMenuItem(
                      key: const ValueKey('workbench-more-rails'),
                      value: 'rails',
                      child: _Toggle(
                        'Rails split in the middle',
                        on: _c.doc!.bb.split,
                      ),
                    ),
                  const PopupMenuItem(
                    key: ValueKey('workbench-more-code'),
                    value: 'code',
                    child: Text('Edit the code'),
                  ),
                  const PopupMenuItem(
                    key: ValueKey('workbench-more-program'),
                    value: 'program',
                    child: Text('Choose the program'),
                  ),
                  const PopupMenuItem(
                    key: ValueKey('workbench-more-wire-list'),
                    value: 'wire-list',
                    child: Text('Wire from a list'),
                  ),
                  if (_c.clip != null)
                    const PopupMenuItem(
                      key: ValueKey('workbench-more-paste'),
                      value: 'paste',
                      child: Text('Paste'),
                    ),
                  const PopupMenuItem(
                    key: ValueKey('workbench-more-layers'),
                    value: 'layers',
                    child: Text('Layers'),
                  ),
                  const PopupMenuItem(
                    key: ValueKey('workbench-more-fit'),
                    value: 'fit',
                    child: Text('Fit to the screen'),
                  ),
                  ...diagramMenuItems(),
                  makeProjectMenuItem(),
                ],
              ),
            ],
            canvas: _body,
            toolBar: _c.ready ? _bar(context) : null,
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_c.loading) {
      return const Center(
        child: OmniProgressBar(semanticLabel: 'Opening the circuit'),
      );
    }
    if (!_c.ready) {
      return Padding(
        padding: OmniInset.pagePadding(context),
        child: OmniFlow(
          children: [
            OmniBanner.error(
              _c.error ?? 'This circuit did not open.',
              key: const ValueKey('workbench-error'),
            ),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 840;
        final canvas = DragTarget<String>(
          onAcceptWithDetails: (d) {
            final state = _canvas.currentState;
            final r = _canvas.currentContext?.findRenderObject() as RenderBox?;
            final l = _c.layout;
            if (state == null || r == null || l == null) return;
            final local = r.globalToLocal(d.offset);
            unawaited(_place(d.data, l.snap(state.toDrawing(local))));
          },
          builder: (context, _, _) => Listener(
            // A touch on the bench takes the keys back from a field.
            onPointerDown: (_) => _focus.requestFocus(),
            child: ValueListenableBuilder<int>(
              valueListenable: _c.simChanged,
              // The run goes on while the bench is in view, whatever the
              // bar below shows.
              builder: (context, _, canvas) => switch (_c.sim) {
                final sim? => SimVisibility(
                  key: ObjectKey(sim),
                  controller: sim,
                  child: canvas!,
                ),
                null => canvas!,
              },
              child: WorkbenchCanvas(
                key: _canvas,
                controller: _c,
                onMenu: _menu,
                onAnnounce: _announce,
                onMessage: (text) => showMessage(
                  text,
                  action: 'Undo',
                  onAction: () => unawaited(_undo()),
                ),
                probing: _panel == BenchPanel.tools && _tool == _Tool.meter,
              ),
            ),
          ),
        );
        // A problem shows above the bench, never over the drawing: the
        // bench gives up the room and keeps its middle in view.
        // A bench made short (the keyboard up under the parts' search, a
        // phone on its side) keeps the drawing and the tool switch, and
        // leaves the banner and the hint out until there is room.
        final bench = LayoutBuilder(
          builder: (context, room) {
            final roomy = room.maxHeight >= _roomyBench;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (roomy)
                  ValueListenableBuilder<int>(
                    valueListenable: _c.simChanged,
                    builder: (context, _, _) => switch (_c.sim) {
                      final sim? when _panel != BenchPanel.tools =>
                        ListenableBuilder(
                          listenable: sim.drawing,
                          builder: (context, _) => _problemStrip(context, sim),
                        ),
                      _ => const SizedBox.shrink(),
                    },
                  ),
                Expanded(child: canvas),
                _toolSwitch(context, hint: roomy),
              ],
            );
          },
        );
        final panel = switch (_panel) {
          BenchPanel.none => null,
          BenchPanel.parts => PartLibrary(
            onPick: (k) => unawaited(_place(k)),
            onClose: () => _setPanel(BenchPanel.none),
          ),
          BenchPanel.tools => _tools(context),
          BenchPanel.layers => LayersPanel(
            controller: _c,
            onClose: () => _setPanel(BenchPanel.none),
            onAddPart: () => _setPanel(BenchPanel.parts),
            onAddWire: () {
              _c.setTool(BenchTool.wire);
              _announce('Wire tool. Tap a pin or a hole to start a wire.');
            },
            onFrame: (id) => _canvas.currentState?.frameItem(id),
            onDeleted: (name) => showMessage(
              'Deleted $name.',
              action: 'Undo',
              onAction: () => unawaited(_undo()),
            ),
          ),
        };
        final code = widget.codePane?.call(context, _c);
        final top = wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ?code,
                  Expanded(child: bench),
                  if (panel != null)
                    SizedBox(
                      width: OmniWidth.of(context).listPaneWidth,
                      child: panel,
                    ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ?code,
                  Expanded(child: bench),
                  if (panel != null)
                    SizedBox(height: box.maxHeight * _panelShare, child: panel),
                ],
              );
        return top;
      },
    );
  }

  /// The bench's one bar, for what is being done: a wire being drawn, a
  /// wire or parts selected, or else the run controls with the parts and
  /// the tools.
  Widget _bar(BuildContext context) {
    final wire = _c.selectedWire;
    final parts = [
      for (final id in _c.selected)
        if (id != 'board') id,
    ];
    final Widget leading;
    final List<Widget> actions;
    if (_c.draft case final d?) {
      leading = Text(
        d.bends.isEmpty
            ? 'Tap where the wire goes. Taps on empty space add bends.'
            : '${d.bends.length} bends. Tap the last bend to take it away.',
        key: const ValueKey('workbench-wire-hint'),
        style: OmniText.captionOf(context),
      );
      actions = [
        OmniIconAction(
          key: const ValueKey('workbench-wire-cancel'),
          icon: Symbols.close_rounded,
          label: 'Cancel the wire',
          onPressed: _c.cancelWire,
        ),
      ];
    } else if (wire != null) {
      leading = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          key: const ValueKey('workbench-colours'),
          children: [
            for (final colour in wireColours)
              _ColourButton(
                colour: colour,
                selected: _c.doc?.wire(wire)?.color == colour,
                onTap: () => unawaited(_c.colourWire(wire, colour)),
              ),
          ],
        ),
      );
      actions = [
        _addPart(),
        _layersToggle(),
        _barAction('delete', Symbols.delete_rounded, 'Delete'),
      ];
    } else if (parts.isNotEmpty) {
      leading = Text(
        parts.length == 1 ? _partName(parts.single) : '${parts.length} parts',
        key: const ValueKey('workbench-selection'),
        style: OmniText.label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
      // On a phone Flip and Duplicate wait under More, so the part's name
      // keeps room to be read.
      final phone = OmniWidth.of(context) == OmniWidth.compact;
      actions = [
        _addPart(),
        _barAction('rotate', Symbols.rotate_right_rounded, 'Rotate'),
        if (!phone) ...[
          _barAction('flip', Symbols.swap_horiz_rounded, 'Flip'),
          _barAction('duplicate', Symbols.content_copy_rounded, 'Duplicate'),
          _layersToggle(),
        ],
        if (parts.length == 1)
          _barAction('props', Symbols.tune_rounded, 'Properties'),
        _barAction('delete', Symbols.delete_rounded, 'Delete'),
        if (phone)
          PopupMenuButton<String>(
            key: const ValueKey('workbench-bar-more'),
            tooltip: 'More',
            icon: const Icon(OmniIcons.more),
            onSelected: (v) => unawaited(_act(v)),
            itemBuilder: (_) => const [
              PopupMenuItem(
                key: ValueKey('workbench-bar-flip'),
                value: 'flip',
                child: Text('Flip'),
              ),
              PopupMenuItem(
                key: ValueKey('workbench-bar-duplicate'),
                value: 'duplicate',
                child: Text('Duplicate'),
              ),
              // Layers stays in reach while a part is selected on a phone.
              PopupMenuItem(
                key: ValueKey('workbench-bar-layers'),
                value: 'layers',
                child: Text('Layers'),
              ),
            ],
          ),
      ];
    } else if ((_c.doc?.parts.isEmpty ?? false) && _c.program.isEmpty) {
      // An empty bench has one thing to do first, and with the parts open
      // the bar says how. A program that needs no parts (the built-in LED)
      // keeps its run controls.
      leading = _panel == BenchPanel.parts
          ? Text(
              // Short, so at large text it stays out of the parts' way.
              'Tap a part to place it, or drag it.',
              key: const ValueKey('workbench-add-hint'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: OmniText.captionOf(context),
            )
          : Align(
              alignment: AlignmentDirectional.centerStart,
              child: OmniButton(
                key: const ValueKey('workbench-add'),
                label: 'Add a part',
                icon: Symbols.add_circle_rounded,
                expand: false,
                onPressed: () => _setPanel(BenchPanel.parts),
              ),
            );
      actions = [
        _layersToggle(),
        _toggle(
          BenchPanel.tools,
          'workbench-tools',
          Symbols.monitoring_rounded,
          'Tools',
        ),
      ];
    } else {
      leading = ValueListenableBuilder<int>(
        valueListenable: _c.simChanged,
        builder: (context, _, _) => switch (_c.sim) {
          final sim? => ListenableBuilder(
            listenable: sim.clock,
            builder: (context, _) => SimRunBar(controller: sim),
          ),
          // Nothing runs until there is a program.
          null => Align(
            alignment: AlignmentDirectional.centerStart,
            child: OmniButton.ghost(
              key: const ValueKey('workbench-program'),
              label: 'Choose a program',
              icon: Symbols.code_rounded,
              expand: false,
              onPressed: () => unawaited(showProgramSheet(context, ref, _c)),
            ),
          ),
        },
      );
      actions = [
        _toggle(
          BenchPanel.parts,
          'workbench-add',
          Symbols.add_circle_rounded,
          'Parts',
        ),
        _layersToggle(),
        _toggle(
          BenchPanel.tools,
          'workbench-tools',
          Symbols.monitoring_rounded,
          'Tools',
        ),
      ];
    }
    return OmniToolBar(
      key: const ValueKey('workbench-bar'),
      leading: leading,
      children: actions,
    );
  }

  /// The wiring warning closed last.
  String? _hidNote;

  /// The run whose problems were closed, and how many it had then.
  SimController? _hidSim;
  var _hidCount = 0;

  /// The first problem the run found, in one banner, with how many more.
  Widget _problemStrip(BuildContext context, SimController sim) {
    // An edit that changed what is joined stopped the run: the one thing
    // to do next is run the new circuit.
    if (_c.runStale && !sim.wantsRun) {
      return Padding(
        padding: OmniInset.pagePadding(context)
            .copyWith(top: OmniGap.inline, bottom: OmniGap.inline),
        child: OmniBanner.info(
          'The wiring changed, so the run stopped.',
          key: const ValueKey('workbench-restart-banner'),
          actionLabel: 'Restart with changes',
          onAction: _c.restartWithChanges,
        ),
      );
    }
    // Code that did not compile or stopped on an error: the line and the
    // way back into the editor.
    if (sim.sketchProblem case final e?) {
      return Padding(
        padding: OmniInset.pagePadding(context)
            .copyWith(top: OmniGap.inline, bottom: OmniGap.inline),
        child: OmniBanner.error(
          'The code did not run. ${e.describe}',
          key: const ValueKey('workbench-code-problem'),
          actionLabel: 'Edit the code',
          onAction: () => unawaited(editBenchCode(context, _c)),
        ),
      );
    }
    // A drawing that cannot work as wired comes before what the run finds.
    final split = _c.notes.where((n) => n.warning).firstOrNull;
    if (split != null && _hidNote != split.message) {
      return Padding(
        padding: OmniInset.pagePadding(context)
            .copyWith(top: OmniGap.inline, bottom: OmniGap.inline),
        child: OmniBanner.warning(
          split.message,
          key: const ValueKey('workbench-wiring-warning'),
          actionLabel: 'Show',
          onAction: () => _setPanel(BenchPanel.tools),
          onClose: () => setState(() => _hidNote = split.message),
        ),
      );
    }
    // Closed, it stays away until the run finds something new.
    if (sim.problems.isEmpty ||
        (identical(sim, _hidSim) && sim.problems.length <= _hidCount)) {
      return const SizedBox.shrink();
    }
    // The worst first, and of those one about a part before one about a
    // board pin, as the part is what the learner wired.
    int rank(SimProblem p) =>
        (p.danger ? 0 : 2) +
        (p.where.any((w) => !w.startsWith('board.')) ? 0 : 1);
    final first = sim.problems.reduce((a, b) => rank(b) < rank(a) ? b : a);
    final more = sim.problems.length - 1;
    return Padding(
      padding: OmniInset.pagePadding(context)
          .copyWith(top: OmniGap.inline, bottom: OmniGap.inline),
      child: OmniBanner(
        key: const ValueKey('workbench-problems'),
        kind: first.danger ? BannerKind.error : BannerKind.warning,
        message: more == 0
            ? first.message
            : '${first.message} And $more more ${more == 1 ? 'problem' : 'problems'}.',
        actionLabel: 'Show',
        onAction: () => _setPanel(BenchPanel.tools),
        onClose: () => setState(() {
          _hidSim = sim;
          _hidCount = sim.problems.length;
        }),
      ),
    );
  }

  /// Move or Wire: what a finger on the bench does, always in view under
  /// it, so a drag never makes a wire by surprise.
  Widget _toolSwitch(BuildContext context, {bool hint = true}) => Padding(
    padding: OmniInset.pagePadding(context)
        .copyWith(top: OmniGap.inline, bottom: OmniGap.inline),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // What a finger does in the tool that is on, beside the switch
        // rather than over the drawing. It is there in both tools, so the
        // bench never jumps as a wire starts or a tool changes.
        if (hint)
          Padding(
            padding: const EdgeInsets.only(bottom: OmniGap.inline),
            child: Text(
              _c.tool == BenchTool.wire
                  ? 'Tap a pin or a hole to start a wire. Drag to look around.'
                  : 'Tap to select. Drag a part to move it, or drag to look '
                        'around.',
              key: const ValueKey('workbench-tool-hint'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: OmniText.captionOf(context),
            ),
          ),
        _toolSegments(context),
      ],
    ),
  );

  Widget _toolSegments(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: OmniWidth.of(context).listPaneWidth,
      ),
      child: OmniSegmented<BenchTool>(
        key: const ValueKey('workbench-tool-switch'),
        segments: const [
          OmniSegment(
            BenchTool.move,
            'Move',
            key: ValueKey('workbench-tool-move'),
          ),
          OmniSegment(
            BenchTool.wire,
            'Wire',
            key: ValueKey('workbench-tool-wire'),
          ),
        ],
        selected: _c.tool,
        onChanged: (t) {
          _c.setTool(t);
          _announce(
            t == BenchTool.wire
                ? 'Wire tool. Tap a pin or a hole to start a wire.'
                : 'Move tool. Tap to select, drag to move.',
          );
        },
      ),
    ),
  );

  /// Layers, in reach from every state of the bar.
  Widget _layersToggle() => _toggle(
    BenchPanel.layers,
    'workbench-layers-open',
    Symbols.layers_rounded,
    'Layers',
  );

  /// The parts library, in reach while something is selected too.
  Widget _addPart() => OmniIconAction(
    key: const ValueKey('workbench-bar-add'),
    icon: Symbols.add_circle_rounded,
    label: 'Add a part',
    selected: _panel == BenchPanel.parts,
    onPressed: () => _setPanel(
      _panel == BenchPanel.parts ? BenchPanel.none : BenchPanel.parts,
    ),
  );

  String _partName(String id) {
    final p = _c.doc?.part(id);
    return partName(id, kind: p?.kind, label: p?.label);
  }

  Widget _barAction(String action, IconData icon, String label) =>
      OmniIconAction(
        key: ValueKey('workbench-bar-$action'),
        icon: icon,
        label: label,
        onPressed: () => unawaited(_act(action)),
      );

  /// Opens or closes a panel beside the bench.
  Widget _toggle(BenchPanel p, String key, IconData icon, String label) =>
      OmniIconAction(
        key: ValueKey(key),
        icon: icon,
        label: label,
        selected: _panel == p,
        onPressed: () => _setPanel(_panel == p ? BenchPanel.none : p),
      );

  Widget _tools(BuildContext context) {
    final sim = _c.sim;
    final palette = OmniPalette.of(context);
    if (sim == null) return const SizedBox.shrink();
    return ColoredBox(
      key: const ValueKey('workbench-tools-panel'),
      color: palette.sheet,
      child: ListView(
        padding: OmniInset.card,
        children: [
          ListenableBuilder(
            listenable: sim.drawing,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SimControls(controller: sim),
                SimProblems(controller: sim),
                if (sim.sketchProblem case final e?)
                  OmniBanner.error(
                    'The code did not run. ${e.describe}',
                    key: const ValueKey('workbench-tools-code-problem'),
                  )
                else if (sim.halted case final why?)
                  OmniBanner.warning('The program stopped: $why'),
                _WiringNotes(notes: _c.notes),
              ],
            ),
          ),
          const SizedBox(height: OmniGap.item),
          SimToolPicker<_Tool>(
            segments: [
              const OmniSegment(
                _Tool.serial,
                'Serial',
                key: ValueKey('workbench-tool-serial'),
              ),
              const OmniSegment(
                _Tool.plotter,
                'Plotter',
                key: ValueKey('workbench-tool-plotter'),
              ),
              const OmniSegment(
                _Tool.logic,
                'Logic',
                key: ValueKey('workbench-tool-logic'),
              ),
              const OmniSegment(
                _Tool.meter,
                'Meter',
                key: ValueKey('workbench-tool-meter'),
              ),
              if (sim.hasNetwork)
                const OmniSegment(
                  _Tool.network,
                  'Network',
                  key: ValueKey('workbench-tool-network'),
                ),
            ],
            // A tool the board has not got (Network on an Uno) shows
            // the serial monitor instead.
            selected: _tool == _Tool.network && !sim.hasNetwork
                ? _Tool.serial
                : _tool,
            onChanged: (t) => setState(() {
              _tool = t;
              if (t != _Tool.meter) sim.setProbe(null);
            }),
          ),
          const SizedBox(height: OmniGap.item),
          switch (_tool) {
            _Tool.network when sim.hasNetwork => SimNetworkPanel(
              controller: sim,
            ),
            _Tool.serial || _Tool.network => SimSerialPanel(controller: sim),
            _Tool.plotter => ListenableBuilder(
              listenable: sim.drawing,
              builder: (context, _) => Plotter(data: sim.plot),
            ),
            _Tool.logic => LogicView(controller: sim),
            _Tool.meter => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SimMeter(controller: sim),
                const SizedBox(height: OmniGap.item),
                _MeterPicker(controller: _c, sim: sim),
              ],
            ),
          },
          // What the board runs, and its code, under the instruments that
          // read it.
          const SizedBox(height: OmniGap.item),
          const OmniSectionHeader('Program'),
          OmniListGroup(
            children: [
              OmniListRow(
                key: const ValueKey('workbench-tools-program'),
                icon: Symbols.code_rounded,
                title: _c.program.label ?? 'No program yet',
                subtitle: 'Pick a lesson\'s or a sample\'s program',
                chevron: true,
                onTap: () => unawaited(showProgramSheet(context, ref, _c)),
              ),
            ],
          ),
          const SizedBox(height: OmniGap.inline),
          ListenableBuilder(
            listenable: sim.drawing,
            builder: (context, _) => BenchCodeCard(controller: _c, sim: sim),
          ),
        ],
      ),
    );
  }

  /// The board the circuit is built on, from the boards the bench runs.
  Future<void> _chooseBoard() async {
    final board = await showPickerSheet<String>(
      context,
      title: 'Board',
      subtitle: 'Wires stay on the pins of the same name',
      selected: _c.doc?.board,
      sections: [
        PickerSection([
          for (final MapEntry(key: id, value: name) in workbenchBoards.entries)
            PickerItem(
              key: ValueKey('workbench-board-$id'),
              value: id,
              title: name,
              subtitle: boardById(id)!.hasChipModel
                  ? 'Runs the compiled program on a model of the chip'
                  : 'Runs your code on the interpreter, with simulated '
                        'Wi-Fi',
              icon: Symbols.developer_board_rounded,
            ),
        ]),
      ],
    );
    if (board != null && board != _c.doc?.board) {
      await _c.setProp('board', 'board', board);
    }
  }

  Future<void> _rename() async {
    final name = await showPromptSheet(
      context,
      title: 'Rename the circuit',
      label: 'Name',
      initial: _c.name,
    );
    if (name != null && name.isNotEmpty) await _c.rename(name);
  }
}

/// With the meter on, picking a part or a net from a list instead of
/// tapping the bench.
class _MeterPicker extends StatelessWidget {
  const _MeterPicker({required this.controller, required this.sim});

  final WorkbenchController controller;
  final SimController sim;

  @override
  Widget build(BuildContext context) {
    final parts = controller.doc?.parts ?? const <BenchPart>[];
    // Nothing above this rebuilds for the run, so the chips listen to the
    // drawing's signal, which a new probe pings, and not to every frame.
    return ListenableBuilder(
      listenable: sim.drawing,
      builder: (context, _) => OmniChipRow.wraps(
        children: [
          for (final p in parts)
            OmniFilterChip(
              key: ValueKey('workbench-meter-${p.id}'),
              label: partName(p.id, kind: p.kind, label: p.label),
              selected: sim.probe == PartProbe(p.id),
              onTap: () => sim.setProbe(PartProbe(p.id)),
            ),
        ],
      ),
    );
  }
}

/// A wire colour as the bench draws it.
class _Swatch extends StatelessWidget {
  const _Swatch(this.colour, {this.size = OmniIconSize.control});

  final String colour;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: SimColors.of(context).wire(colour),
      shape: BoxShape.circle,
      border: Border.all(color: OmniPalette.of(context).line),
    ),
  );
}

class _ColourButton extends StatelessWidget {
  /// The ring round the wire colour picked.
  static const _ring = 2.0;

  const _ColourButton({
    required this.colour,
    required this.selected,
    required this.onTap,
  });

  final String colour;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: '$colour wire',
    child: InkWell(
      key: ValueKey('workbench-colour-$colour'),
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: SizedBox(
        width: OmniTarget.primary,
        height: OmniTarget.primary,
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(OmniGap.text),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected
                    ? OmniPalette.of(context).accent
                    : Colors.transparent,
                width: _ring,
              ),
            ),
            child: _Swatch(colour, size: OmniIconSize.standard),
          ),
        ),
      ),
    ),
  );
}

/// The wiring notes: habits that work but invite a mistake, each with why
/// and the lesson that teaches it, quiet beside the problems.
class _WiringNotes extends StatelessWidget {
  const _WiringNotes({required this.notes});

  final List<BenchNote> notes;

  @override
  Widget build(BuildContext context) {
    if (notes.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const ValueKey('workbench-notes'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const OmniSectionHeader('Wiring notes'),
        OmniListGroup(
          children: [
            for (final (i, n) in notes.indexed)
              OmniListRow(
                key: ValueKey('workbench-note-${n.code}-$i'),
                icon: n.warning ? OmniIcons.warning : OmniIcons.info,
                title: n.message,
                subtitle: n.reason,
                subtitleLines: 3,
                divider: i < notes.length - 1,
              ),
          ],
        ),
      ],
    );
  }
}

/// A menu choice that is on or off, its words on the same edge as the
/// other choices and a tick at the end while it is on.
class _Toggle extends StatelessWidget {
  const _Toggle(this.label, {required this.on});

  final String label;
  final bool on;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: on,
    child: Row(
      children: [
        Expanded(child: Text(label)),
        if (on)
          Icon(
            OmniIcons.check,
            size: OmniIconSize.control,
            color: OmniPalette.of(context).accent,
          ),
      ],
    ),
  );
}
