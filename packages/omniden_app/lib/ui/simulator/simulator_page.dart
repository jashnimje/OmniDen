/// The simulator as a full-screen tool: the drawing, with the serial
/// monitor and the plotter the maker tools use, a logic view of chosen
/// pins, and a meter probe that reads any net's voltage or any part's
/// current, over one bar of run controls.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_sim/omniden_sim.dart' show formatMilliamps;

import '../design/design.dart';
import '../tools/plotter.dart';
import '../tools/terminal_screen.dart';
import 'circuit_view.dart';
import 'logic_view.dart';
import 'part_names.dart';
import 'sim_controller.dart';
import 'sim_network.dart';
import 'sim_panels.dart';

enum SimTool { serial, plotter, logic, meter, network }

class SimulatorPage extends StatefulWidget {
  const SimulatorPage({
    super.key,
    required this.controller,
    this.initialView = CircuitViewKind.breadboard,
    this.title = 'Simulator',
  });

  final SimController controller;
  final CircuitViewKind initialView;
  final String title;

  @override
  State<SimulatorPage> createState() => _SimulatorPageState();
}

class _SimulatorPageState extends State<SimulatorPage> {
  late var _view = widget.initialView;
  var _tool = SimTool.serial;

  SimController get _c => widget.controller;

  @override
  void dispose() {
    // The block under this page still listens to the controller, and the
    // tree is locked while this page goes, so the probe clears after.
    final c = _c;
    scheduleMicrotask(() => c.setProbe(null));
    super.dispose();
  }

  void _openTerminal() => Navigator.of(context).push(
    ToolPageRoute<void>(
      builder: (_) => TerminalScreen(
        title: widget.title,
        subtitle: 'Simulated serial',
        source: SimSerialSource(_c),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ToolPage(
      title: widget.title,
      actions: [
        PopupMenuButton<String>(
          key: const ValueKey('sim-more'),
          tooltip: 'More',
          icon: const Icon(OmniIcons.more),
          onSelected: (v) => switch (v) {
            'terminal' => _openTerminal(),
            'measure' => _c.measureSpeed(),
            _ => null,
          },
          itemBuilder: (_) => const [
            PopupMenuItem(
              key: ValueKey('sim-open-terminal'),
              value: 'terminal',
              child: Text('Open in the terminal'),
            ),
            PopupMenuItem(
              key: ValueKey('sim-measure'),
              value: 'measure',
              child: Text('Measure the speed on this device'),
            ),
          ],
        ),
      ],
      toolBar: OmniToolBar(
        leading: ListenableBuilder(
          listenable: _c.clock,
          builder: (context, _) => SimRunBar(controller: _c),
        ),
        children: const [],
      ),
      canvas: (context) => SimVisibility(
        controller: _c,
        child: LayoutBuilder(
          builder: (context, box) {
            final padding = omniPagePadding(
              context,
              OmniInsets.bottom(context),
            );
            // Side by side on a wide screen, so the drawing and the serial
            // monitor are both in view; stacked on a phone.
            // A landscape window wide enough for both goes side by side too.
            final landscape =
                box.maxWidth >= 600 && box.maxWidth > box.maxHeight * 1.05;
            if (box.maxWidth >= wideSimulatorWidth || landscape) {
              // Room for the four tool names on one line in a small window.
              final wide = box.maxWidth >= 1000;
              return Row(
                key: const ValueKey('sim-page'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: wide ? 3 : 1,
                    child: ListView(
                      key: const ValueKey('sim-page-drawing'),
                      padding: padding.copyWith(right: OmniGap.item),
                      children: _drawing(
                        context,
                        maxHeight: 0.72,
                        withControls: false,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: wide ? 2 : 1,
                    child: ListView(
                      key: const ValueKey('sim-page-tools'),
                      padding: padding.copyWith(left: OmniGap.item),
                      // The controls lead the side column, in view above
                      // the fold beside the drawing they work.
                      children: [
                        ..._controls(context),
                        const SizedBox(height: OmniGap.section),
                        ..._tools(context),
                      ],
                    ),
                  ),
                ],
              );
            }
            return ListView(
              key: const ValueKey('sim-page'),
              padding: padding,
              children: [
                ..._drawing(context, maxHeight: 0.36),
                const SizedBox(height: OmniGap.section),
                ..._tools(context),
              ],
            );
          },
        ),
      ),
    );
  }

  /// The view switch, the drawing at most [maxHeight] of the screen, and
  /// the controls and problems under it.
  List<Widget> _drawing(
    BuildContext context, {
    required double maxHeight,
    bool withControls = true,
  }) => [
    OmniSegmented<CircuitViewKind>(
      segments: const [
        OmniSegment(
          CircuitViewKind.breadboard,
          'Breadboard',
          key: ValueKey('sim-page-view-breadboard'),
        ),
        OmniSegment(
          CircuitViewKind.schematic,
          'Schematic',
          key: ValueKey('sim-page-view-schematic'),
        ),
      ],
      selected: _view,
      onChanged: (v) => setState(() => _view = v),
    ),
    const SizedBox(height: OmniGap.item),
    CircuitView(
      controller: _c,
      kind: _view,
      probing: _tool == SimTool.meter,
      maxScale: 2,
      maxHeight: maxHeight,
    ),
    if (withControls) ..._controls(context),
  ];

  /// The circuit's note, a slow-speed reading, a control on each input
  /// part, the problems and why the program stopped.
  List<Widget> _controls(BuildContext context) => [
    const SizedBox(height: OmniGap.item),
    ListenableBuilder(
      listenable: _c.drawing,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_c.source.note case final note?)
            Text(note, style: OmniText.captionOf(context)),
          if (_c.measured case final m?)
            Padding(
              padding: const EdgeInsets.only(top: OmniGap.inline),
              child: OmniBanner.info(
                'On this device the simulator runs at $m.',
                key: const ValueKey('sim-measured'),
              ),
            ),
          const SizedBox(height: OmniGap.inline),
          SimControls(controller: _c),
          SimProblems(controller: _c),
          if (_c.sketchProblem case final e?)
            Padding(
              padding: const EdgeInsets.only(top: OmniGap.inline),
              child: OmniBanner.error(
                'The code did not run. ${e.describe}',
                key: const ValueKey('sim-page-sketch-error'),
              ),
            )
          else if (_c.halted case final why?)
            Padding(
              padding: const EdgeInsets.only(top: OmniGap.inline),
              child: OmniBanner.warning(
                'The program stopped: $why',
                key: const ValueKey('sim-page-halted'),
              ),
            ),
        ],
      ),
    ),
  ];

  /// The serial monitor, plotter, logic view and meter, one at a time.
  List<Widget> _tools(BuildContext context) => [
    SimToolPicker<SimTool>(
      segments: [
        const OmniSegment(
          SimTool.serial,
          'Serial',
          key: ValueKey('sim-tool-serial'),
        ),
        const OmniSegment(
          SimTool.plotter,
          'Plotter',
          key: ValueKey('sim-tool-plotter'),
        ),
        const OmniSegment(
          SimTool.logic,
          'Logic',
          key: ValueKey('sim-tool-logic'),
        ),
        const OmniSegment(
          SimTool.meter,
          'Meter',
          key: ValueKey('sim-tool-meter'),
        ),
        if (_c.hasNetwork)
          const OmniSegment(
            SimTool.network,
            'Network',
            key: ValueKey('sim-tool-network'),
          ),
      ],
      selected: _tool,
      onChanged: (t) => setState(() {
        _tool = t;
        if (t != SimTool.meter) _c.setProbe(null);
      }),
    ),
    const SizedBox(height: OmniGap.item),
    switch (_tool) {
      SimTool.serial => SimSerialPanel(controller: _c),
      SimTool.plotter => ListenableBuilder(
        listenable: _c.drawing,
        builder: (context, _) => Plotter(data: _c.plot),
      ),
      SimTool.logic => LogicView(controller: _c),
      SimTool.meter => SimMeter(controller: _c),
      SimTool.network => SimNetworkPanel(controller: _c),
    },
  ];
}

/// From this width the full-screen simulator puts its tools beside the
/// drawing, as it does in any landscape window from 600 wide.
const wideSimulatorWidth = 840.0;

/// The serial monitor: what the program prints, and a line to send it.
class SimSerialPanel extends StatefulWidget {
  const SimSerialPanel({super.key, required this.controller});

  final SimController controller;

  @override
  State<SimSerialPanel> createState() => _SimSerialPanelState();
}

class _SimSerialPanelState extends State<SimSerialPanel> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text;
    widget.controller.writeSerial('$text\n');
    widget.controller.terminal.sent('$text\n'.codeUnits, DateTime.now());
    _input.clear();
    // The lines follow the drawing, which moves only when the program
    // answers, so the sent line shows now.
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    return Column(
      key: const ValueKey('sim-serial'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          // Shorter on a phone, so the line to send stays in view.
          height: (MediaQuery.sizeOf(context).height * 0.2).clamp(140, 220),
          decoration: OmniDepth.surface(
            color: palette.raised,
            radius: BorderRadius.circular(OmniRadii.field),
          ),
          padding: OmniInset.card,
          child: ListenableBuilder(
            listenable: widget.controller.drawing,
            builder: (context, _) {
              final lines = widget.controller.terminal.all;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (_scroll.hasClients) {
                  _scroll.jumpTo(_scroll.position.maxScrollExtent);
                }
              });
              if (lines.isEmpty) {
                return Text(
                  'Nothing printed yet. Run the program to see what it says.',
                  style: OmniText.captionOf(context),
                );
              }
              return ListView.builder(
                key: const ValueKey('sim-serial-lines'),
                controller: _scroll,
                itemCount: lines.length,
                itemBuilder: (context, i) {
                  final l = lines[i];
                  return Text(
                    '${l.sent ? '> ' : ''}${l.text}',
                    style: OmniText.monoMedium.copyWith(
                      color: l.sent ? palette.accent : palette.text,
                    ),
                  );
                },
              );
            },
          ),
        ),
        const SizedBox(height: OmniGap.item),
        OmniTextField(
          label: 'Send a line',
          fieldKey: const ValueKey('sim-serial-input'),
          controller: _input,
          style: OmniText.monoMedium,
          helper: 'Ends with a new line',
          textInputAction: TextInputAction.send,
          onSubmitted: (_) => _send(),
          action: OmniIconAction(
            key: const ValueKey('sim-serial-send'),
            icon: OmniIcons.enter,
            label: 'Send',
            color: palette.accent,
            onPressed: _send,
          ),
        ),
      ],
    );
  }
}

/// The meter probe: tap a wire or a pin for its voltage, a part for the
/// current through it.
class SimMeter extends StatelessWidget {
  const SimMeter({super.key, required this.controller});

  final SimController controller;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final (what, reading) = switch (c.probe) {
          null => (
            'Meter',
            'Tap a wire or a pin in the drawing to read its voltage, or a '
                'part to read the current through it.',
          ),
          NetProbe(:final net) => (
            'Voltage on ${_netName(c, net)}',
            switch (c.voltsOn(net)) {
              null => 'Floating: nothing drives it, so it reads noise.',
              final v => '${v.toStringAsFixed(2)} V',
            },
          ),
          PartProbe(:final part) => (
            'Current through ${partName(part, kind: c.wiring.parts[part]?.spec.kind, label: c.wiring.parts[part]?.spec.label)}',
            formatMilliamps(c.amps[part] ?? 0),
          ),
        };
        return Container(
          key: const ValueKey('sim-meter'),
          decoration: OmniDepth.surface(
            color: palette.raised,
            radius: BorderRadius.circular(OmniRadii.field),
          ),
          padding: OmniInset.card,
          child: Row(
            children: [
              Icon(Symbols.electric_meter_rounded, color: palette.accent),
              const SizedBox(width: OmniGap.item),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(what, style: OmniText.label),
                    const SizedBox(height: OmniGap.text),
                    Text(
                      reading,
                      key: const ValueKey('sim-meter-reading'),
                      style: c.probe == null
                          ? OmniText.captionOf(context)
                          : OmniText.section,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static String _netName(SimController c, int index) =>
      netName(c.wiring.network.nets[index], c.circuit);
}

/// The simulated board's serial port, for the terminal screen.
class SimSerialSource extends TerminalSource {
  SimSerialSource(this.controller);

  final SimController controller;
  final _ended = StreamController<String>.broadcast();

  @override
  Stream<List<int>> get incoming => controller.serialBytes;

  @override
  Stream<String> get ended => _ended.stream;

  @override
  bool get hasBaud => false;

  @override
  bool get canReset => true;

  @override
  Future<String?> open(int baud) async => null;

  @override
  Future<String?> send(List<int> bytes) async {
    controller.writeSerial(String.fromCharCodes(bytes));
    return null;
  }

  @override
  Future<String?> setBaud(int baud) async => null;

  @override
  Future<String?> reset() async {
    controller.reset();
    return null;
  }

  @override
  Future<void> close() => _ended.close();
}
