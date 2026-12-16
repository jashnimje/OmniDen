/// Simulate on a sample's page: for a board with a chip model, the
/// sample's circuit and its compiled program in a simulator block; for any
/// other board, a plain line that the simulator for it is coming.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omniden_sim/omniden_sim.dart' show boardById;

import '../../tools/samples/sample_index.dart';
import '../design/design.dart';
import '../tools/tool_providers.dart';
import '../learn/learn_data.dart' show learnSimHostProvider;
import 'sim_host.dart';
import 'simulator_block.dart';
import '../workbench/workbench_list_page.dart' show OpenOnWorkbench;

/// Whether the simulator can run programs for [board] yet.
bool canSimulate(String board) => boardById(board)?.chip != null;

/// The sample board key a board in the home is, from its board setting
/// ("picow" and "rp2040" are the Pico W), or null when it has none.
String? sampleBoardOf(Map<String, Object?> device) {
  final type = (device['settings'] as Map?)?['board'];
  return switch (type) {
    'picow' || 'rp2040' || 'pico_w' => 'pico_w',
    final String t when sampleBoards.containsKey(t) => t,
    _ => null,
  };
}

/// The board a sample opens on, so its simulator runs from the start:
/// the first of [yours] (the user's boards, the one used last first) that
/// the sample is built for and the simulator runs, else the first board
/// of the sample the simulator runs, else its first board. Every other
/// board stays one tap away on the page.
String defaultSampleBoard(Sample s, Iterable<String> yours) {
  for (final b in yours) {
    if (s.boards.contains(b) && canSimulate(b)) return b;
  }
  return s.boards.where(canSimulate).firstOrNull ?? s.boards.first;
}

/// Where a sample's circuit and program sit among the app's assets.
String sampleCircuitAsset(Sample s) => 'assets/samples/${s.id}/circuit.yaml';
String sampleHexAsset(Sample s, String board) =>
    'assets/samples/${s.id}/$board.hex';

/// What a sample's circuit says it leaves out or stands in for: its
/// opening comment lines.
String? circuitNote(String yaml) {
  final head = yaml
      .split('\n')
      .takeWhile((l) => l.startsWith('#'))
      .map((l) => l.substring(1).trim())
      .join(' ')
      .trim();
  return head.isEmpty ? null : head;
}

/// Reads a sample's circuit and program for [board], or null when the
/// sample has none for it.
Future<SimSource?> loadSampleSim(
  AssetBundle bundle,
  Sample sample,
  String board,
) async {
  try {
    final circuit = await bundle.loadString(sampleCircuitAsset(sample));
    final hex = await bundle.loadString(sampleHexAsset(sample, board));
    return SimSource(circuit: circuit, hex: hex, note: circuitNote(circuit));
  } on Object {
    return null;
  }
}

class SampleSimulator extends ConsumerStatefulWidget {
  const SampleSimulator({
    super.key,
    required this.sample,
    required this.board,
    this.host,
    this.start = false,
    this.fullScreen = false,
  });

  final Sample sample;
  final String board;

  /// Opens the simulator at once, without waiting for Simulate, and with
  /// [fullScreen] goes on to the full-screen view.
  final bool start;
  final bool fullScreen;

  /// Where the simulation runs; a test passes [LocalSimHost.new].
  final SimHostFactory? host;

  @override
  ConsumerState<SampleSimulator> createState() => _SampleSimulatorState();
}

class _SampleSimulatorState extends ConsumerState<SampleSimulator> {
  Future<SimSource?>? _loading;
  String? _for;

  @override
  void initState() {
    super.initState();
    if (widget.start && canSimulate(widget.board)) {
      _start();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Scrollable.ensureVisible(context);
      });
    }
  }

  @override
  void didUpdateWidget(SampleSimulator old) {
    super.didUpdateWidget(old);
    if (old.board != widget.board || old.sample.id != widget.sample.id) {
      _loading = null;
    }
  }

  void _start() {
    setState(() {
      _for = widget.board;
      _loading = loadSampleSim(
        ref.read(sampleBundleProvider),
        widget.sample,
        widget.board,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!canSimulate(widget.board)) {
      final other = widget.sample.boards.where(canSimulate).firstOrNull;
      return Text(
        other == null
            ? 'Simulator for this board is coming.'
            : 'Simulator for this board is coming. Pick the '
                  '${sampleBoards[other]?.name ?? other} to simulate it now.',
        key: const ValueKey('sample-sim-coming'),
        style: OmniText.captionOf(context),
      );
    }
    final loading = _for == widget.board ? _loading : null;
    if (loading == null) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: OmniButton.ghost(
          key: const ValueKey('sample-simulate'),
          label: 'Simulate',
          icon: OmniIcons.play,
          expand: false,
          onPressed: _start,
        ),
      );
    }
    return FutureBuilder<SimSource?>(
      future: loading,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const OmniProgressBar(semanticLabel: 'Loading the simulator');
        }
        final source = snap.data;
        if (source == null) {
          return Text(
            'This sample has no circuit for the simulator yet.',
            key: const ValueKey('sample-sim-missing'),
            style: OmniText.captionOf(context),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SimulatorBlock(
              key: ValueKey('sample-sim-${widget.sample.id}-${widget.board}'),
              source: source,
              host: widget.host ?? ref.read(learnSimHostProvider),
              autoRun: true,
              openFullScreen: widget.fullScreen && _for == widget.board,
              title: widget.sample.title,
              // The page and its Simulator header already name it.
              showTitle: false,
            ),
            const SizedBox(height: OmniGap.inline),
            OpenOnWorkbench(
              key: const ValueKey('sample-workbench'),
              args: () => {
                'name': widget.sample.title,
                'board': widget.board,
                'circuit': source.circuit,
                'from': 'sample ${widget.sample.id}',
                'program': {
                  'hex': ?source.hex,
                  'label': 'Sample: ${widget.sample.title}',
                },
              },
            ),
          ],
        );
      },
    );
  }
}
