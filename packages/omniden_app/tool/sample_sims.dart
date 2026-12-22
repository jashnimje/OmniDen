// Builds the programs the simulator runs for the samples: every sample
// whose board has a chip model (the Uno and the Nano) gets its circuit
// checked and its sketch compiled for the circuit's board, to
// assets/samples/<id>/<board>.hex.
//
//   dart run tool/sample_sims.dart [--only id] [--check]
//
// --check only validates the circuits and that each hex is there and
// loads. The build needs arduino-cli with the pinned AVR core and the
// libraries index.json pins (dart run tool/samples.dart compile
// --install-libs installs them).
import 'dart:convert';
import 'dart:io';

import 'package:omniden_catalog/omniden_catalog.dart' show builtInCatalog;
import 'package:omniden_sim/omniden_sim.dart';

/// The boards with a chip model, and their arduino-cli board ids, from
/// the catalogue, built at the core version their build entry pins.
final _simBoards = {
  for (final b in builtInCatalog.boards)
    if (b.simulate.chipModel != null) b.id: b.toolchains.arduino!.fqbn,
};
final _avr = builtInCatalog.board('uno').toolchains.arduino!;
final _core = _avr.package;
final _coreVersion = _avr.version;

Future<void> main(List<String> args) async {
  final only = _option(args, '--only');
  final checkOnly = args.contains('--check');
  final samples = Directory('assets/samples');
  final index = jsonDecode(
    File('${samples.path}/index.json').readAsStringSync(),
  ) as Map<String, Object?>;
  if (!checkOnly) await _checkCore();
  final build = Directory.systemTemp.createTempSync('omniden-sample-sims');
  var failures = 0;
  var built = 0;
  for (final raw in (index['samples'] as List).cast<Map<String, Object?>>()) {
    final id = raw['id'] as String;
    if (only != null && id != only) continue;
    final boards = [
      for (final b in (raw['boards'] as List).cast<String>())
        if (_simBoards.containsKey(b)) b,
    ];
    if (boards.isEmpty) continue;
    final dir = '${samples.path}/$id';
    final circuitFile = File('$dir/circuit.yaml');
    if (!circuitFile.existsSync()) {
      stderr.writeln('$id: no circuit.yaml');
      failures++;
      continue;
    }
    final loaded = loadCircuit(circuitFile.readAsStringSync());
    for (final issue in loaded.issues) {
      stderr.writeln('$id: circuit.yaml: $issue');
    }
    final circuit = loaded.circuit;
    if (circuit == null || !loaded.ok) {
      failures++;
      continue;
    }
    final board = circuit.board;
    if (!boards.contains(board)) {
      stderr.writeln(
        '$id: the circuit is for $board, not a board the sample lists',
      );
      failures++;
      continue;
    }
    final hex = File('$dir/$board.hex');
    if (!checkOnly) {
      final ok = await _compile(
        id: id,
        sketch: dir,
        fqbn: _simBoards[board]!,
        out: '${build.path}/$id-$board',
        to: hex,
      );
      if (!ok) {
        failures++;
        continue;
      }
      built++;
    }
    if (!hex.existsSync()) {
      stderr.writeln('$id: no $board.hex, run without --check');
      failures++;
      continue;
    }
    try {
      final sim = Simulation(circuit, hex: hex.readAsStringSync());
      sim.runFor(const Duration(milliseconds: 20));
      await sim.dispose();
      stdout.writeln('$id: $board.hex loads and runs');
    } on Object catch (e) {
      stderr.writeln('$id: $board.hex did not run: $e');
      failures++;
    }
  }
  build.deleteSync(recursive: true);
  stdout.writeln(checkOnly ? 'Checked.' : 'Built $built programs.');
  if (failures > 0) {
    stderr.writeln('$failures failed.');
    exit(1);
  }
}

String? _option(List<String> args, String name) {
  final i = args.indexOf(name);
  return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
}

Future<void> _checkCore() async {
  final r = await Process.run('arduino-cli', ['core', 'list']);
  final line = '${r.stdout}'
      .split('\n')
      .where((l) => l.startsWith('$_core '))
      .firstOrNull;
  if (line == null || !line.contains(_coreVersion)) {
    stderr.writeln(
      'Needs $_core $_coreVersion: arduino-cli core install $_core@$_coreVersion',
    );
    exit(1);
  }
}

Future<bool> _compile({
  required String id,
  required String sketch,
  required String fqbn,
  required String out,
  required File to,
}) async {
  final r = await Process.run('arduino-cli', [
    'compile',
    '--fqbn',
    fqbn,
    '--build-path',
    out,
    '--output-dir',
    '$out/out',
    sketch,
  ]);
  if (r.exitCode != 0) {
    stderr.writeln('$id ($fqbn) did not build:\n${r.stdout}\n${r.stderr}');
    return false;
  }
  File('$out/out/$id.ino.hex').copySync(to.path);
  return true;
}
