/// Simulate on a sample's page: for a board with a chip model, the
/// sample's circuit and its compiled program in a simulator block; for the
/// ESP32, ESP8266 and Pico W, the same circuit moved to that board's pins
/// with the sample's source on the interpreter; for any other board, a
/// plain line that the simulator for it is coming.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omniden_sim/omniden_sim.dart'
    show boardById, loadCircuit, retargetCircuit;

import '../../tools/samples/sample_index.dart';
import '../design/design.dart';
import '../tools/tool_providers.dart';
import '../learn/learn_data.dart' show learnSimHostProvider;
import 'sim_host.dart';
import 'simulator_block.dart';
import '../workbench/workbench_list_page.dart' show OpenOnWorkbench;

/// Whether the simulator can run compiled programs for [board].
bool canSimulate(String board) => boardById(board)?.chip != null;

/// Whether the simulator runs a sample on [board] at all: compiled on a
/// chip model, or its source on the interpreter.
bool simulates(String board) => boardById(board) != null;

/// The sample build a simulated board takes: its own, or the one made for
/// the board it shares a core and pins with (an S3 takes the ESP32's, a
/// Nano the Uno's).
String sampleBoardFor(String board) => switch (board) {
  'esp32s3' || 'esp32c3' => 'esp32',
  'd1_mini' => 'esp8266',
  'pico2_w' => 'pico_w',
  'nano' => 'uno',
  _ => board,
};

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
    if (s.boards.contains(b) && simulates(b)) return b;
  }
  return s.boards.where(canSimulate).firstOrNull ??
      s.boards.where(simulates).firstOrNull ??
      s.boards.first;
}

/// Where a sample's circuit and program sit among the app's assets.
String sampleCircuitAsset(Sample s) => 'assets/samples/${s.id}/circuit.yaml';

/// The circuit drawn for one sample board, when its wiring has wires the
/// shared circuit cannot move there (the radar's serial port on the ESP32
/// and Pico W): `circuit.esp32.yaml`.
String sampleBoardCircuitAsset(Sample s, String board) =>
    'assets/samples/${s.id}/circuit.${sampleBoardFor(board)}.yaml';

/// The circuit drawn for the 3.3 V boards, when the shared one runs a part
/// from 5 V into their pins: `circuit.3v3.yaml`, drawn on the ESP32 and
/// moved to the others.
String sample3v3CircuitAsset(Sample s) =>
    'assets/samples/${s.id}/circuit.3v3.yaml';

bool _threeVolt(String board) => (boardById(board)?.family.volts ?? 5) < 4;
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

/// Each GPIO of the sample's wiring on [from] to the one the same wire
/// takes on [to], matched by what the wire is for: "LCD SDA" on the Uno
/// is "LCD SDA, through the level shifter" on a 3.3 V board.
Map<int, int> sampleGpioMap(Sample s, String from, String to) {
  String what(SampleWire w) => w.part.split(',').first.trim();
  final there = {
    for (final w in s.wiring[to] ?? const <SampleWire>[])
      if (w.gpio != null) what(w): w.gpio!,
  };
  return {
    for (final w in s.wiring[from] ?? const <SampleWire>[])
      if ((w.gpio, there[what(w)]) case (final a?, final b?)) a: b,
  };
}

/// Reads a sample's circuit and program for [board], or null when the
/// sample has none for it. A board with no chip model gets the circuit
/// moved onto its pins and the sample's source for the interpreter.
Future<SimSource?> loadSampleSim(
  AssetBundle bundle,
  Sample sample,
  String board,
) async {
  try {
    final circuit = await bundle.loadString(sampleCircuitAsset(sample));
    final note = circuitNote(circuit);
    if (canSimulate(board)) {
      final hex = await bundle.loadString(sampleHexAsset(sample, board));
      return SimSource(circuit: circuit, hex: hex, note: note);
    }
    final sketch = await bundle.loadString(sample.asset);
    final own =
        await _loadOrNull(bundle, sampleBoardCircuitAsset(sample, board)) ??
        (_threeVolt(board)
            ? await _loadOrNull(bundle, sample3v3CircuitAsset(sample))
            : null);
    final drawn = loadCircuit(own ?? circuit).circuit;
    if (drawn == null) return null;
    final ownNote = own == null ? note : circuitNote(own);
    if (drawn.board == board) {
      return SimSource(circuit: own ?? circuit, sketch: sketch, note: ownNote);
    }
    final moved = retargetCircuit(
      drawn,
      board,
      sampleGpioMap(sample, drawn.board, sampleBoardFor(board)),
    );
    if (moved == null) return null;
    return SimSource(
      circuit: moved.toJsonString(),
      sketch: sketch,
      note: ownNote,
    );
  } on Object {
    return null;
  }
}

Future<String?> _loadOrNull(AssetBundle bundle, String key) async {
  try {
    return await bundle.loadString(key);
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
    if (widget.start && simulates(widget.board)) {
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
    if (!simulates(widget.board)) {
      final other = widget.sample.boards.where(simulates).firstOrNull;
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
                  'sketch': ?source.sketch,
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
