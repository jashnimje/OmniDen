/// The simulator block a lesson or a sample shows: the board and its parts
/// drawn live, a control on each input part, the run bar and any wiring
/// problems, with a way into the full-screen view.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../design/design.dart';
import 'circuit_view.dart';
import 'sim_controller.dart';
import 'sim_core.dart';
import 'sim_host.dart';
import 'sim_panels.dart';
import 'simulator_page.dart';

export 'sim_core.dart' show SimSource;

class SimulatorBlock extends StatefulWidget {
  /// Runs [source]. [host] picks where it runs, a background isolate
  /// unless a test passes [LocalSimHost.new]. [controller] shares a run
  /// that is already going; the block then leaves it running when it goes.
  const SimulatorBlock({
    super.key,
    this.source,
    this.controller,
    this.host,
    this.autoRun = false,
    this.openFullScreen = false,
    this.title,
    this.showTitle = true,
  }) : assert(source != null || controller != null);

  final SimSource? source;
  final SimController? controller;
  final SimHostFactory? host;

  /// Starts running as soon as it is on screen.
  final bool autoRun;

  /// Goes straight on to the full-screen view.
  final bool openFullScreen;

  /// The heading; the circuit's own title when not given.
  final String? title;

  /// Whether the block shows [title] over its run bar. A page whose own
  /// header already names the circuit passes false, and the full-screen
  /// button sits at the end of the run bar.
  final bool showTitle;

  @override
  State<SimulatorBlock> createState() => _SimulatorBlockState();
}

class _SimulatorBlockState extends State<SimulatorBlock> {
  late final SimController _c =
      widget.controller ?? SimController(widget.source!, host: widget.host);
  var _view = CircuitViewKind.breadboard;

  @override
  void initState() {
    super.initState();
    if (widget.autoRun && _c.canRun) _c.run();
    if (widget.openFullScreen && _c.load.ok) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_fullScreen());
      });
    }
  }

  @override
  void dispose() {
    if (widget.controller == null) _c.dispose();
    super.dispose();
  }

  Future<void> _fullScreen() => Navigator.of(context).push(
    ToolPageRoute<void>(
      builder: (_) =>
          SimulatorPage(controller: _c, initialView: _view, title: _title),
    ),
  );

  String get _title =>
      widget.title ?? (_c.load.ok ? _c.circuit.title : null) ?? 'Simulator';

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final fullScreen = OmniIconAction(
      key: const ValueKey('sim-full-screen'),
      icon: Symbols.fullscreen_rounded,
      label: 'Open the simulator full screen',
      onPressed: _fullScreen,
    );
    return Container(
      key: const ValueKey('simulator-block'),
      decoration: OmniDepth.surface(
        color: palette.card,
        radius: BorderRadius.circular(OmniRadii.card),
      ),
      padding: OmniInset.card,
      child: !_c.load.ok
          ? OmniBanner.warning(
              _c.error ?? 'This circuit did not load.',
              key: const ValueKey('sim-error'),
            )
          : SimVisibility(
              controller: _c,
              child: ListenableBuilder(
                listenable: _c.drawing,
                builder: (context, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.showTitle)
                      Row(
                        children: [
                          Expanded(
                            child: Text(_title, style: OmniText.cardTitle),
                          ),
                          fullScreen,
                        ],
                      ),
                    if (_c.source.note case final note?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: OmniGap.inline),
                        child: Text(
                          note,
                          key: const ValueKey('sim-note'),
                          style: OmniText.captionOf(context),
                        ),
                      ),
                    if (_c.error case final e?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: OmniGap.inline),
                        child: OmniBanner.info(
                          e,
                          key: const ValueKey('sim-error'),
                        ),
                      ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: ListenableBuilder(
                            listenable: _c.clock,
                            builder: (context, _) => SimRunBar(controller: _c),
                          ),
                        ),
                        if (!widget.showTitle) fullScreen,
                      ],
                    ),
                    const SizedBox(height: OmniGap.inline),
                    OmniSegmented<CircuitViewKind>(
                      segments: const [
                        OmniSegment(
                          CircuitViewKind.breadboard,
                          'Breadboard',
                          key: ValueKey('sim-view-breadboard'),
                        ),
                        OmniSegment(
                          CircuitViewKind.schematic,
                          'Schematic',
                          key: ValueKey('sim-view-schematic'),
                        ),
                      ],
                      selected: _view,
                      onChanged: (v) => setState(() => _view = v),
                    ),
                    const SizedBox(height: OmniGap.item),
                    CircuitView(controller: _c, kind: _view, maxHeight: 0.45),
                    const SizedBox(height: OmniGap.item),
                    SimControls(controller: _c),
                    SimProblems(controller: _c),
                    if (_c.sketchProblem case final e?)
                      Padding(
                        padding: const EdgeInsets.only(top: OmniGap.inline),
                        child: OmniBanner.error(
                          'The code did not run. ${e.describe}',
                          key: const ValueKey('sim-sketch-error'),
                        ),
                      )
                    else if (_c.halted case final why?)
                      Padding(
                        padding: const EdgeInsets.only(top: OmniGap.inline),
                        child: OmniBanner.warning(
                          'The program stopped: $why',
                          key: const ValueKey('sim-halted'),
                        ),
                      ),
                    if (_c.serialText.isNotEmpty)
                      Text(
                        _lastLine(_c.serialText),
                        key: const ValueKey('sim-last-line'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OmniText.monoMedium.copyWith(
                          color: palette.muted,
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// The last line the program printed, for the block's one-line monitor.
String _lastLine(String text) {
  final lines = text
      .split(RegExp(r'\r?\n'))
      .where((l) => l.trim().isNotEmpty)
      .toList();
  return lines.isEmpty ? '' : 'Serial: ${lines.last}';
}
