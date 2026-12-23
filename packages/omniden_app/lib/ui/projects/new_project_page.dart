/// New project, with four starts and Blank first: a blank breadboard on a
/// board, a lesson (its circuit, code, parts, goal and check), a sample
/// (its circuit and program), or a file (a circuit file, a diagram.json or
/// a project zip).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omniden_sim/omniden_sim.dart' show boards, boardById;

import '../../api/project_calls.dart';
import '../../state/providers.dart';
import '../../tools/samples/sample_index.dart';
import '../design/design.dart';
import '../learn/learn_data.dart';
import '../simulator/sample_simulator.dart' show loadSampleSim;
import '../tools/tool_providers.dart'
    show sampleBundleProvider, samplesProvider;
import 'project_actions.dart';
import 'project_data.dart';
import 'project_page.dart';

/// Where a new project starts.
enum ProjectStart { blank, lesson, sample, file }

class NewProjectPage extends ConsumerStatefulWidget {
  const NewProjectPage({super.key, this.start = ProjectStart.blank});

  final ProjectStart start;

  @override
  ConsumerState<NewProjectPage> createState() => _NewProjectPageState();
}

class _NewProjectPageState extends ConsumerState<NewProjectPage> {
  late var _start = widget.start;
  final _name = TextEditingController();
  final _goal = TextEditingController();
  String? _board;
  LessonSummary? _lesson;
  Sample? _sample;
  PickedPhoto? _file;
  var _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _goal.dispose();
    super.dispose();
  }

  Future<void> _pickBoard() async {
    final b = await showPickerSheet<String>(
      context,
      title: 'Board',
      selected: _board,
      sections: [
        PickerSection([
          for (final b in boards.values)
            PickerItem(
              key: ValueKey('new-board-${b.id}'),
              value: b.id,
              title: b.name,
              icon: OmniIcons.board,
            ),
        ]),
      ],
    );
    if (b != null && mounted) setState(() => _board = b);
  }

  Future<void> _pickLesson() async {
    final list = await ref.read(learnListProvider.future);
    if (!mounted) return;
    final lessons = {
      for (final t in list.tracks)
        for (final l in t.lessons) l.id: l,
    };
    final id = await showPickerSheet<String>(
      context,
      title: 'Lesson',
      selected: _lesson?.id,
      sections: [
        for (final t in list.tracks)
          PickerSection(title: t.title, [
            for (final l in t.lessons)
              PickerItem(
                key: ValueKey('new-lesson-${l.id}'),
                value: l.id,
                title: l.title,
              ),
          ]),
      ],
    );
    if (id != null && mounted) setState(() => _lesson = lessons[id]);
  }

  Future<void> _pickSample() async {
    final samples = await ref.read(samplesProvider.future);
    if (!mounted) return;
    final id = await showPickerSheet<String>(
      context,
      title: 'Sample',
      selected: _sample?.id,
      sections: [
        PickerSection([
          for (final s in samples)
            PickerItem(
              key: ValueKey('new-sample-${s.id}'),
              value: s.id,
              title: s.title,
              subtitle: s.summary,
            ),
        ]),
      ],
    );
    if (id != null && mounted) {
      setState(() => _sample = samples.where((s) => s.id == id).firstOrNull);
    }
  }

  Future<void> _pickFile() async {
    final f = await ref.read(projectFilePickerProvider)();
    if (f != null && mounted) setState(() => _file = f);
  }

  bool get _ready => switch (_start) {
    ProjectStart.blank => true,
    ProjectStart.lesson => _lesson != null,
    ProjectStart.sample => _sample != null,
    ProjectStart.file => _file != null,
  };

  String get _missing => switch (_start) {
    ProjectStart.lesson => 'Pick a lesson first.',
    ProjectStart.sample => 'Pick a sample first.',
    _ => 'Pick a file first.',
  };

  Future<Json?> _args() async {
    final named = {
      if (_name.text.trim().isNotEmpty) 'name': _name.text.trim(),
      if (_goal.text.trim().isNotEmpty) 'goal': _goal.text.trim(),
    };
    switch (_start) {
      case ProjectStart.blank:
        return {...named, 'board': ?_board};
      case ProjectStart.lesson:
        return {...named, 'lesson': _lesson!.id};
      case ProjectStart.sample:
        final s = _sample!;
        final board = s.boards.first;
        final bundle = ref.read(sampleBundleProvider);
        final source = await loadSampleSim(bundle, s, board);
        if (source == null) return null;
        return {
          'name': s.title,
          ...named,
          'text': source.circuit,
          'sample': s.id,
          'sketch': source.sketch ?? await bundle.loadString(s.asset),
        };
      case ProjectStart.file:
        return {...named, 'text': utf8.decode(_file!.bytes)};
    }
  }

  Future<void> _create() async {
    final container = containerOf(ref);
    setState(() => _busy = true);
    final Json reply;
    final zip =
        _start == ProjectStart.file &&
        _file!.name.toLowerCase().endsWith('.zip');
    if (zip) {
      reply = await callEngineIn(container, ProjectCalls.import, {
        'data': base64Encode(_file!.bytes),
      });
    } else {
      final args = await _args();
      if (args == null) {
        if (mounted) setState(() => _busy = false);
        showMessage('That sample has no circuit to start from.');
        return;
      }
      reply = await callEngineIn(container, ProjectCalls.create, args);
    }
    container.invalidate(projectListProvider);
    if (!mounted) return;
    setState(() => _busy = false);
    if (reply['ok'] != true) return;
    final id = '${(reply['project'] as Map)['id']}';
    // The new project takes this page's place, so back goes to Make.
    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => ProjectPage(id: id)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'New project',
    commitLabel: _busy ? 'Starting' : 'Start the project',
    commitKey: const ValueKey('new-project-start'),
    onCommit: _ready && !_busy ? () => unawaited(_create()) : null,
    missing: _ready ? null : _missing,
    children: (context) => [
      OmniSegmented<ProjectStart>(
        key: const ValueKey('new-project-from'),
        segments: const [
          OmniSegment(
            ProjectStart.blank,
            'Blank',
            key: ValueKey('new-from-blank'),
          ),
          OmniSegment(
            ProjectStart.lesson,
            'A lesson',
            key: ValueKey('new-from-lesson'),
          ),
          OmniSegment(
            ProjectStart.sample,
            'A sample',
            key: ValueKey('new-from-sample'),
          ),
          OmniSegment(
            ProjectStart.file,
            'A file',
            key: ValueKey('new-from-file'),
          ),
        ],
        selected: _start,
        onChanged: (v) => setState(() => _start = v),
      ),
      switch (_start) {
        ProjectStart.blank => OmniFormRow(
          key: const ValueKey('new-board'),
          label: 'Board',
          value: _board == null
              ? 'The one used last'
              : boardById(_board!)?.name ?? _board!,
          onTap: () => unawaited(_pickBoard()),
        ),
        ProjectStart.lesson => OmniFormRow(
          key: const ValueKey('new-lesson'),
          label: 'Lesson',
          value: _lesson?.title ?? 'Pick one',
          helper:
              'Its circuit, code, parts and goal, and its check as the '
              'first test',
          onTap: () => unawaited(_pickLesson()),
        ),
        ProjectStart.sample => OmniFormRow(
          key: const ValueKey('new-sample'),
          label: 'Sample',
          value: _sample?.title ?? 'Pick one',
          helper: 'Its circuit and program, on the board it runs on',
          onTap: () => unawaited(_pickSample()),
        ),
        ProjectStart.file => OmniFormRow(
          key: const ValueKey('new-file'),
          label: 'File',
          value: _file?.name ?? 'Pick one',
          helper: 'A circuit file, a diagram.json or a project zip',
          onTap: () => unawaited(_pickFile()),
        ),
      },
      OmniTextField(
        label: 'Name',
        fieldKey: const ValueKey('new-name'),
        controller: _name,
        hint: switch (_start) {
          ProjectStart.lesson => _lesson?.title ?? 'The lesson\'s title',
          ProjectStart.sample => _sample?.title ?? 'The sample\'s title',
          _ => 'Porch light',
        },
      ),
      OmniTextField(
        label: 'What it is for',
        fieldKey: const ValueKey('new-goal'),
        controller: _goal,
        hint: 'Turn the porch light on when someone walks up after dark',
      ),
    ],
  );
}
