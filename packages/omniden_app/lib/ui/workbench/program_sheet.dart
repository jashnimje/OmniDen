/// Choosing the program a workbench circuit runs: a lesson's program or a
/// sample's compiled one.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../state/providers.dart' show showMessage;
import '../../tools/samples/sample_index.dart';
import '../design/design.dart';
import '../learn/learn_data.dart';
import '../simulator/sample_simulator.dart'
    show canSimulate, sampleHexAsset, sampleBoardFor;
import '../tools/tool_providers.dart';
import 'workbench_controller.dart';

Future<void> showProgramSheet(
  BuildContext context,
  WidgetRef ref,
  WorkbenchController c,
) => showOmniSheet<void>(context, builder: (_) => _ProgramSheet(controller: c));

class _ProgramSheet extends ConsumerStatefulWidget {
  const _ProgramSheet({required this.controller});

  final WorkbenchController controller;

  @override
  ConsumerState<_ProgramSheet> createState() => _ProgramSheetState();
}

class _ProgramSheetState extends ConsumerState<_ProgramSheet> {
  bool _busy = false;

  WorkbenchController get _c => widget.controller;

  Future<void> _pick(Future<bool> Function() set) async {
    setState(() => _busy = true);
    final ok = await set();
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.of(context).pop();
  }

  /// A sample's source, with its compiled program where there is one for
  /// the board, so it runs on every board it is written for.
  Future<void> _sample(Sample s) => _pick(() async {
    final board = _c.doc?.board ?? 'uno';
    final bundle = ref.read(sampleBundleProvider);
    Future<String?> load(String asset) async {
      try {
        return await bundle.loadString(asset);
      } on Object {
        return null;
      }
    }

    final sketch = await load(s.asset);
    final hex = canSimulate(board)
        ? await load(sampleHexAsset(s, sampleBoardFor(board)))
        : null;
    if (sketch == null && hex == null) {
      showMessage('The ${s.title} sample has no program for this board.');
      return false;
    }
    return _c.setProgram(hex: hex, sketch: sketch, label: 'Sample: ${s.title}');
  });

  @override
  Widget build(BuildContext context) {
    final board = _c.doc?.board ?? 'uno';
    final samples = ref.watch(samplesProvider).value ?? const <Sample>[];
    final lessonsLoad = ref.watch(learnListProvider);
    final lessons = lessonsLoad.value;
    // Every sample written for the board: compiled on a board with a chip
    // model, its source on the interpreter elsewhere.
    final runnable = [
      for (final s in samples)
        if (s.boards.contains(sampleBoardFor(board))) s,
    ];
    final current = _c.program.label;
    return OmniSheet(
      key: const ValueKey('workbench-program-sheet'),
      title: 'Program',
      subtitle: current ?? 'What the board runs',
      children: [
        if (_busy) const OmniProgressBar(semanticLabel: 'Loading the program'),
        const OmniSectionHeader('Lessons'),
        if (lessons == null && lessonsLoad.hasError)
          OmniBanner.error(
            'The lessons did not load.',
            key: const ValueKey('workbench-program-lessons-error'),
            actionLabel: 'Try again',
            onAction: () => ref.invalidate(learnListProvider),
          )
        else if (lessons == null)
          const OmniProgressBar(semanticLabel: 'Loading the lessons')
        else
          OmniListGroup.collection(
            children: [
              for (final t in lessons.tracks)
                for (final l in t.lessons)
                  OmniListRow(
                    key: ValueKey('workbench-program-lesson-${l.id}'),
                    leading: _LessonNumber(l.number),
                    title: l.title,
                    subtitle: t.title,
                    selected: _isCurrent(current, 'Lesson', l.title),
                    onTap: _busy
                        ? null
                        : () => unawaited(
                            _pick(
                              () => _c.setProgram(
                                lesson: l.id,
                                label: 'Lesson: ${l.title}',
                              ),
                            ),
                          ),
                  ),
            ],
          ),
        const OmniSectionHeader('Samples'),
        OmniListGroup.collection(
          children: [
            for (final s in runnable)
              OmniListRow(
                key: ValueKey('workbench-program-sample-${s.id}'),
                icon: Symbols.code_rounded,
                title: s.title,
                subtitle: s.summary,
                selected: _isCurrent(current, 'Sample', s.title),
                onTap: _busy ? null : () => unawaited(_sample(s)),
              ),
          ],
        ),
      ],
    );
  }
}

/// Whether the program now on the bench is [title]: picked here it reads
/// "Lesson: ..." or "Sample: ...", copied with a lesson just its title.
bool _isCurrent(String? current, String kind, String title) =>
    current == title || current == '$kind: $title';

/// A lesson's number where a row's icon goes, so lessons read apart.
class _LessonNumber extends StatelessWidget {
  const _LessonNumber(this.number);

  final int number;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    return Container(
      width: OmniIconSize.box,
      height: OmniIconSize.box,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: palette.raised,
        borderRadius: BorderRadius.circular(OmniRadii.iconBox),
      ),
      child: Text(
        '$number',
        style: OmniText.label.tabular.copyWith(color: palette.text),
      ),
    );
  }
}
