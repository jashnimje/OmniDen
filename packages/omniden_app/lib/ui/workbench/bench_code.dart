/// The code beside the circuit: the sketch the board runs, opened in the
/// sketch editor and run on Done, with the line an error is on marked.
/// Edited code runs on the interpreter on every board, offline.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_sim/omniden_sim.dart' show boardById;

import '../design/design.dart';
import '../learn/code_view.dart';
import '../learn/lesson_code.dart' show editSketch;
import '../simulator/sim_controller.dart';
import 'workbench_controller.dart';

/// What a circuit with no program starts from.
const benchStarterSketch = '''void setup() {
  Serial.begin(115200);
  Serial.println("Hello from the bench");
}

void loop() {
}
''';

/// The label code edited on the bench runs under.
const benchCodeLabel = 'Your code';

/// Opens the code in the editor, and on Done runs what came back. True
/// when new code was set.
Future<bool> editBenchCode(BuildContext context, WorkbenchController c) async {
  final current = c.program.sketch ?? benchStarterSketch;
  final edited = await editSketch(
    context,
    code: current,
    original: current,
    title: 'Edit the code',
    resetLabel: 'Go back to the code as it was',
  );
  if (edited == null || edited.trim().isEmpty) return false;
  // Unchanged code that is already the program needs no new run.
  if (edited == c.program.sketch && c.program.hex == null) return false;
  return c.setProgram(sketch: edited, label: benchCodeLabel, run: true);
}

/// Where the board's program runs, in a line.
String runsOn(WorkbenchController c) {
  final board = boardById(c.doc?.board ?? '');
  final p = c.program;
  if (p.isEmpty) return 'No program yet. Write one or pick a lesson.';
  final compiled = p.hex != null && (board?.hasChipModel ?? false);
  return compiled
      ? 'The compiled program on a model of the chip'
      : 'Your code on the interpreter, offline. Timing is close, not exact.';
}

/// The code in the tools: what runs and Edit, and with an error the
/// sketch with the line it points at.
class BenchCodeCard extends StatelessWidget {
  const BenchCodeCard({super.key, required this.controller, this.sim});

  final WorkbenchController controller;
  final SimController? sim;

  @override
  Widget build(BuildContext context) {
    final sketch = controller.program.sketch;
    final problem = sim?.sketchProblem;
    return Column(
      key: const ValueKey('workbench-code'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OmniListGroup(
          children: [
            OmniListRow(
              key: const ValueKey('workbench-code-edit'),
              icon: Symbols.edit_note_rounded,
              title: sketch == null ? 'Write the code' : 'Edit the code',
              subtitle: runsOn(controller),
              subtitleLines: 3,
              chevron: true,
              divider: false,
              onTap: () => unawaited(editBenchCode(context, controller)),
            ),
          ],
        ),
        // The code shows here when it has an error, with that line marked;
        // otherwise the instruments below keep the room.
        if ((sketch, problem) case (final code?, final p?)) ...[
          const SizedBox(height: OmniGap.inline),
          SketchCodeView(
            key: const ValueKey('workbench-code-view'),
            source: code,
            errorLine: p.line,
          ),
        ],
      ],
    );
  }
}
