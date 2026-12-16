/// Try it: each exercise with its task, what changes in the wiring when it
/// has its own circuit, the learner's own code run in the simulator, a
/// check of that code, and the hint and the answer behind a tap. The first
/// exercise not passed yet carries the page's main Check.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../api/learn_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import '../simulator/sim_controller.dart';
import '../simulator/simulator_block.dart';
import 'code_view.dart';
import 'learn_data.dart';
import 'lesson_code.dart';
import 'lesson_page.dart';
import 'lesson_text.dart';

class LessonTrySection extends StatelessWidget {
  const LessonTrySection({super.key, required this.lesson});

  final LessonView lesson;

  @override
  Widget build(BuildContext context) {
    final l = lesson;
    final current = l.exercises
        .where((e) => !l.exercisesPassed.contains(e.number))
        .firstOrNull
        ?.number;
    return OmniFlow(
      children: [
        LessonCard(children: [LessonMarkdown(l.sections['Try it'] ?? '')]),
        if (l.exercises.isEmpty)
          Text(
            'No exercises in this lesson.',
            style: OmniText.captionOf(context),
          ),
        for (final e in l.exercises)
          OmniBlock.item(
            child: ExerciseCard(
              key: ValueKey('exercise-${e.number}'),
              lesson: l,
              exercise: e,
              passed: l.exercisesPassed.contains(e.number),
              current: e.number == current,
            ),
          ),
      ],
    );
  }
}

class ExerciseCard extends ConsumerStatefulWidget {
  const ExerciseCard({
    super.key,
    required this.lesson,
    required this.exercise,
    required this.passed,
    this.current = false,
  });

  final LessonView lesson;
  final ExerciseView exercise;
  final bool passed;

  /// The first exercise not passed: its Check is the main action.
  final bool current;

  @override
  ConsumerState<ExerciseCard> createState() => _ExerciseCardState();
}

class _ExerciseCardState extends ConsumerState<ExerciseCard> {
  /// The learner's own code, kept by the engine for when they come back.
  late String? _code = widget.lesson.mySketch(exercise: widget.exercise.number);
  var _hint = false;
  var _showAnswer = false;
  String? _answer;
  var _loadingAnswer = false;
  CheckView? _result;
  var _checking = false;
  SimController? _run;
  final _resultKey = GlobalKey();

  ExerciseView get _e => widget.exercise;
  LessonView get _l => widget.lesson;
  String get _mine => _code ?? _l.sketch;
  String get _circuit => _e.circuit ?? _l.circuit;
  int get _n => _e.number;

  @override
  void dispose() {
    _run?.dispose();
    super.dispose();
  }

  /// Keeps [code] as the learner's own, or forgets it when it is the
  /// lesson's sketch again.
  Future<void> _keep(String code) async {
    final mine = code == _l.sketch ? null : code;
    // The running simulator runs the old code, so it stops until Run
    // starts the new code.
    final old = _run;
    setState(() {
      _code = mine;
      _result = null;
      _run = null;
    });
    old?.dispose();
    await callEngine(
      ref,
      LearnCalls.sketch,
      LearnCalls.sketchArgs(_l.id, exercise: _n, source: mine),
    );
  }

  Future<void> _edit() async {
    final code = await editSketch(
      context,
      code: _mine,
      original: _l.sketch,
      title: 'Exercise $_n',
    );
    if (code == null || !mounted) return;
    await _keep(code);
  }

  void _simulate() {
    final old = _run;
    final own = _code != null;
    setState(
      () => _run = SimController(
        SimSource(
          circuit: _circuit,
          // The lesson's sketch, unchanged, runs as compiled.
          hex: own ? null : _l.lesson['hex'] as String?,
          sketch: _mine,
          note: own ? interpreterNote : null,
        ),
        host: ref.read(learnSimHostProvider),
      ),
    );
    old?.dispose();
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final r = await callEngine(
      ref,
      LearnCalls.verify,
      LearnCalls.verifyArgs(_l.id, exercise: _n, source: _mine),
    );
    if (!mounted) return;
    setState(() {
      _checking = false;
      _result = r['ok'] == true ? CheckView(r) : null;
    });
    revealSoon(_resultKey);
    if (r['ok'] == true) refreshLesson(ref, _l.id);
  }

  Future<void> _toggleAnswer() async {
    if (_showAnswer || _answer != null) {
      setState(() => _showAnswer = !_showAnswer);
      return;
    }
    setState(() => _loadingAnswer = true);
    final r = await callEngine(ref, LearnCalls.show, {
      'id': _l.id,
      'answers': true,
    });
    if (!mounted) return;
    final list = ((r['lesson'] as Map?)?['exercises'] as List?) ?? const [];
    final mine = list.cast<Map>().where((x) => x['number'] == _n).firstOrNull;
    setState(() {
      _loadingAnswer = false;
      _answer = mine?['answer'] as String?;
      _showAnswer = _answer != null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final e = _e;
    final error = _result?.sketchError;
    final passed = widget.passed || _result?.passed == true;
    final canCheck = _l.simulates && !_checking;
    final checkLabel = _checking ? 'Checking…' : 'Check';
    final check = widget.current
        ? OmniButton(
            key: ValueKey('exercise-$_n-check'),
            label: checkLabel,
            icon: OmniIcons.check,
            onPressed: canCheck ? _check : null,
          )
        : OmniButton.ghost(
            key: ValueKey('exercise-$_n-check'),
            label: checkLabel,
            icon: OmniIcons.check,
            onPressed: canCheck ? _check : null,
          );
    final runLabel = _run == null ? 'Run it' : 'Run again';
    return OmniCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Exercise $_n: ${e.title}',
                    style: OmniText.heading.copyWith(color: palette.text),
                  ),
                ),
              ),
              if (passed)
                Icon(
                  OmniIcons.check,
                  key: ValueKey('exercise-$_n-done'),
                  color: palette.accent,
                  semanticLabel: 'Passed',
                ),
            ],
          ),
          const SizedBox(height: OmniGap.inline),
          Text(e.task, style: OmniText.body.copyWith(color: palette.text)),
          if (e.circuit != null) ...[
            const SizedBox(height: OmniGap.item),
            _NewWiring(lesson: _l, exercise: _n),
          ],
          if (_code != null) ...[
            const SizedBox(height: OmniGap.item),
            Text(
              'Your code',
              style: OmniText.label.copyWith(color: palette.muted),
            ),
            const SizedBox(height: OmniGap.text),
            SketchCodeView(
              key: ValueKey('exercise-$_n-mine'),
              source: _mine,
              errorLine: (error?['line'] as num?)?.toInt(),
            ),
          ],
          const SizedBox(height: OmniGap.item),
          OmniActionBar(
            secondary: e.changesCode
                ? OmniButton.ghost(
                    key: ValueKey('exercise-$_n-edit'),
                    label: 'Edit',
                    icon: OmniIcons.edit,
                    onPressed: _edit,
                  )
                : OmniButton.ghost(
                    key: ValueKey('exercise-$_n-simulate'),
                    label: runLabel,
                    icon: OmniIcons.play,
                    onPressed: _simulate,
                  ),
            primary: check,
            missing: _l.simulates
                ? null
                : 'The simulator has no ${_l.lacks} yet, so this check runs '
                      'only on the real board.',
          ),
          KeyedSubtree(
            key: _resultKey,
            child: error != null
                ? Padding(
                    padding: const EdgeInsets.only(top: OmniGap.item),
                    child: OmniBanner.error(
                      '${error['describe'] ?? error['message']}',
                      key: ValueKey('exercise-$_n-error'),
                      actionLabel: 'Edit',
                      onAction: _edit,
                    ),
                  )
                : _result == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: OmniGap.item),
                    child: CheckResultCard(
                      result: _result!,
                      key: ValueKey('exercise-$_n-result'),
                    ),
                  ),
          ),
          if (_run case final c?) ...[
            const SizedBox(height: OmniGap.item),
            SimulatorBlock(
              key: ValueKey(c),
              controller: c,
              autoRun: true,
              title: _code == null ? 'The lesson\'s code' : 'Your code',
            ),
          ],
          const SizedBox(height: OmniGap.inline),
          OmniListGroup.collection(
            children: [
              if (e.changesCode)
                OmniListRow(
                  key: ValueKey('exercise-$_n-simulate'),
                  icon: Symbols.play_circle_rounded,
                  title: _run == null
                      ? 'Run it in the simulator'
                      : 'Run it again',
                  subtitle: _code == null
                      ? 'The lesson\'s code, before you change it'
                      : 'Your code',
                  onTap: _simulate,
                ),
              OmniListRow(
                key: ValueKey('exercise-$_n-show-hint'),
                icon: Symbols.lightbulb_rounded,
                title: _hint ? 'Hide the hint' : 'Show a hint',
                onTap: () => setState(() => _hint = !_hint),
                divider: !_hint,
              ),
              if (_hint)
                Padding(
                  key: ValueKey('exercise-$_n-hint'),
                  padding: const EdgeInsets.only(bottom: OmniGap.item),
                  child: Text(
                    e.hint,
                    style: OmniText.body.copyWith(color: palette.text),
                  ),
                ),
              OmniListRow(
                key: ValueKey('exercise-$_n-show-answer'),
                icon: Symbols.visibility_rounded,
                title: _loadingAnswer
                    ? 'Getting the answer…'
                    : _showAnswer
                    ? 'Hide the answer'
                    : 'Show the answer',
                onTap: _loadingAnswer ? null : _toggleAnswer,
                divider: false,
              ),
              if (_showAnswer)
                if (_answer case final a?)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!e.changesCode)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: OmniGap.inline,
                          ),
                          child: Text(
                            'The code stays as it is. This exercise is '
                            'about the wiring and what you measure.',
                            style: OmniText.body.copyWith(color: palette.text),
                          ),
                        ),
                      SketchCodeView(
                        source: a,
                        key: ValueKey('exercise-$_n-answer'),
                      ),
                      if (e.changesCode) ...[
                        const SizedBox(height: OmniGap.inline),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: OmniButton.ghost(
                            key: ValueKey('exercise-$_n-use-answer'),
                            label: 'Use the answer as my code',
                            expand: false,
                            onPressed: () => _keep(a),
                          ),
                        ),
                      ],
                    ],
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What the exercise's own circuit adds to the lesson's: each wiring step
/// it has that the lesson does not.
class _NewWiring extends ConsumerWidget {
  const _NewWiring({required this.lesson, required this.exercise});

  final LessonView lesson;
  final int exercise;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = OmniPalette.of(context);
    final mine = ref.watch(
      lessonWiringProvider((id: lesson.id, exercise: exercise)),
    );
    final base = ref.watch(
      lessonWiringProvider((id: lesson.id, exercise: null)),
    );
    final had = {for (final s in base.value?.steps ?? const []) s.line};
    final added = [
      for (final s in mine.value?.steps ?? const <WireStepView>[])
        if (!had.contains(s.line)) s.line,
    ];
    if (!mine.hasValue || !base.hasValue) return const SizedBox.shrink();
    return Container(
      key: ValueKey('exercise-$exercise-wiring'),
      padding: OmniInset.row,
      decoration: BoxDecoration(
        color: palette.raised,
        borderRadius: BorderRadius.circular(OmniRadii.field),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            added.isEmpty
                ? 'This exercise has its own circuit, wired as the lesson\'s.'
                : 'This exercise has its own circuit. What it changes:',
            style: OmniText.label.copyWith(color: palette.muted),
          ),
          for (final line in added) ...[
            const SizedBox(height: OmniGap.text),
            Text(line, style: OmniText.body.copyWith(color: palette.text)),
          ],
        ],
      ),
    );
  }
}
