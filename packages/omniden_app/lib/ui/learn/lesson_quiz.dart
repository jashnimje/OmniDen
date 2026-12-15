/// Done: what was learned, the three-question quiz scored by the engine
/// through `learn.done`, and Next.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/learn_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import 'learn_data.dart';
import 'lesson_page.dart';
import 'lesson_text.dart';

class LessonDoneSection extends ConsumerStatefulWidget {
  const LessonDoneSection({super.key, required this.lesson});

  final LessonView lesson;

  @override
  ConsumerState<LessonDoneSection> createState() => _LessonDoneSectionState();
}

class _LessonDoneSectionState extends ConsumerState<LessonDoneSection> {
  late final List<int?> _picked = List.filled(widget.lesson.quiz.length, null);
  Map<String, Object?>? _marks;
  String? _next;
  var _sending = false;

  bool get _answered => _picked.every((p) => p != null);

  Future<void> _submit() async {
    setState(() => _sending = true);
    final r = await callEngine(
      ref,
      LearnCalls.done,
      LearnCalls.doneArgs(
        widget.lesson.id,
        quiz: [for (final p in _picked) p!],
      ),
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (r['ok'] == true) {
        _marks = (r['quiz'] as Map?)?.cast<String, Object?>();
        _next = r['next'] as String?;
      }
    });
    if (r['ok'] == true) refreshLesson(ref, widget.lesson.id);
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lesson;
    final palette = OmniPalette.of(context);
    final marks = (_marks?['marks'] as List?)?.cast<Map>();
    final next = _next ?? (l.isDone || marks != null ? l.after : null);
    final nextTitle = next == null
        ? null
        : ref.watch(learnListProvider).value?.lessonById(next)?.title;
    return OmniFlow(
      children: [
        LessonCard(children: [LessonMarkdown(l.sections['Done'] ?? '')]),
        OmniCard(
          key: const ValueKey('lesson-quiz'),
          title: 'Three questions',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, q) in l.quiz.indexed) ...[
                if (i > 0) const SizedBox(height: OmniGap.field),
                Text('${i + 1}. ${q.question}', style: OmniText.bodyStrong),
                const SizedBox(height: OmniGap.text),
                RadioGroup<int>(
                  groupValue: _picked[i],
                  onChanged: (v) =>
                      marks != null ? null : setState(() => _picked[i] = v),
                  child: Column(
                    children: [
                      for (final (j, c) in q.choices.indexed)
                        RadioListTile<int>(
                          key: ValueKey('quiz-$i-$j'),
                          value: j,
                          contentPadding: EdgeInsets.zero,
                          title: Text(c, style: OmniText.body),
                        ),
                    ],
                  ),
                ),
                if (marks != null && i < marks.length)
                  _Mark(mark: marks[i].cast<String, Object?>(), i: i),
              ],
              const SizedBox(height: OmniGap.item),
              if (marks != null) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    '${_marks!['right']} of ${_marks!['of']} right',
                    key: const ValueKey('quiz-score'),
                    style: OmniText.heading.copyWith(color: palette.text),
                  ),
                ),
                const SizedBox(height: OmniGap.inline),
              ],
              if (marks == null)
                OmniButton(
                  key: const ValueKey('quiz-submit'),
                  label: _sending ? 'Marking…' : 'Check my answers',
                  onPressed: _answered && !_sending ? _submit : null,
                )
              else
                OmniButton.ghost(
                  key: const ValueKey('quiz-again'),
                  label: 'Try the questions again',
                  onPressed: () => setState(() {
                    _marks = null;
                    _picked.fillRange(0, _picked.length, null);
                  }),
                ),
            ],
          ),
        ),
        if (l.isDone || marks != null)
          const OmniBanner.info(
            'This lesson is done.',
            key: ValueKey('lesson-done'),
          ),
        if (next != null)
          OmniButton(
            key: const ValueKey('lesson-next'),
            label: nextTitle == null ? 'Next lesson' : 'Next: $nextTitle',
            icon: OmniIcons.chevron,
            onPressed: () => openNextLesson(context, next),
          )
        else if (marks == null && !l.isDone)
          OmniButton.ghost(
            key: const ValueKey('lesson-mark-done'),
            label: 'Mark done without the questions',
            onPressed: () async {
              final r = await callEngine(
                ref,
                LearnCalls.done,
                LearnCalls.doneArgs(l.id),
              );
              if (!mounted || r['ok'] != true) return;
              setState(() => _next = r['next'] as String?);
              refreshLesson(ref, l.id);
            },
          ),
      ],
    );
  }
}

class _Mark extends StatelessWidget {
  const _Mark({required this.mark, required this.i});

  final Map<String, Object?> mark;
  final int i;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final right = mark['right'] == true;
    return Container(
      key: ValueKey('quiz-mark-$i'),
      margin: const EdgeInsets.only(top: OmniGap.text),
      padding: OmniInset.row,
      decoration: BoxDecoration(
        color: right ? palette.accentSoft : palette.badSoft,
        borderRadius: BorderRadius.circular(OmniRadii.field),
      ),
      child: Text(
        right
            ? 'Right. ${mark['why']}'
            : 'The answer is ${mark['answer']}. ${mark['why']}',
        style: OmniText.body.copyWith(
          color: right ? palette.onAccentSoft : palette.text,
        ),
      ),
    );
  }
}
