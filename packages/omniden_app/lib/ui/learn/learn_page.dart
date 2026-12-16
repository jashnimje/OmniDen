/// Learn electronics: the tracks in order with progress, each track's
/// lessons with done and next marked, and Continue to the next lesson.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../design/design.dart';
import 'learn_data.dart';
import 'lesson_page.dart';

void openLesson(BuildContext context, String id) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => LessonPage(id: id)));

void openTrack(BuildContext context, String id) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => TrackPage(id: id)));

/// "Lesson 6 of Uno and Nano".
String lessonPlace(LessonSummary l, LearnList list) =>
    'Lesson ${l.number} of ${list.track(l.track)?.title ?? l.track}';

class LearnPage extends ConsumerWidget {
  const LearnPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(learnListProvider);
    return ListPage(
      title: 'Learn electronics',
      state: OmniLoad.of(
        list,
        error: 'The lessons did not load.',
        onRetry: () => ref.invalidate(learnListProvider),
      ),
      children: (context) {
        final l = list.requireValue;
        final next = l.nextLesson;
        return [
          if (next != null)
            OmniSection(
              children: [LearnContinueCard(lesson: next, list: l)],
            )
          else
            const OmniBanner.info(
              'Every lesson is done. Open any of them to go over it again.',
              key: ValueKey('learn-all-done'),
            ),
          OmniSection(
            title: 'Tracks',
            children: [
              for (final (i, t) in l.tracks.indexed)
                _trackCard(context, t, i + 1),
            ],
          ),
        ];
      },
    );
  }
}

/// The next lesson, with Continue: on Learn and on the Make tab.
class LearnContinueCard extends StatelessWidget {
  const LearnContinueCard({
    super.key,
    required this.lesson,
    required this.list,
  });

  final LessonSummary lesson;
  final LearnList list;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final started = lesson.state != 'new';
    return OmniCard(
      key: const ValueKey('learn-continue-card'),
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            started ? 'Carry on' : 'Up next',
            style: OmniText.label.copyWith(color: palette.muted),
          ),
          const SizedBox(height: OmniSpace.xs),
          Text(lesson.title, style: OmniText.section),
          const SizedBox(height: OmniSpace.xs),
          Text(
            '${lessonPlace(lesson, list)}. ${lesson.goal}',
            style: OmniText.captionOf(context),
          ),
          const SizedBox(height: OmniSpace.md),
          OmniButton(
            key: const ValueKey('learn-continue'),
            // A lesson not begun is started, not continued.
            label: started ? 'Continue' : 'Start',
            icon: OmniIcons.play,
            onPressed: () => openLesson(context, lesson.id),
          ),
        ],
      ),
    );
  }
}

/// One track as a card: its step number, summary and progress.
Widget _trackCard(BuildContext context, TrackView track, int step) {
  final palette = OmniPalette.of(context);
  final done = track.done;
  final of = track.of;
  final count = done == 0
      ? '$of lessons'
      : done == of
      ? 'All $of lessons done'
      : '$done of $of lessons done';
  return Semantics(
    button: true,
    label: 'Track $step, ${track.title}, $count. ${track.summary}',
    onTap: () => openTrack(context, track.id),
    excludeSemantics: true,
    child: OmniCard(
      key: ValueKey('learn-track-${track.id}'),
      onTap: () => openTrack(context, track.id),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StepBadge(
            text: '$step',
            done: of > 0 && done == of,
            current: done > 0 && done < of,
          ),
          const SizedBox(width: OmniSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(track.title, style: OmniText.cardTitle),
                const SizedBox(height: OmniSpace.xs),
                Text(track.summary, style: OmniText.captionOf(context)),
                const SizedBox(height: OmniSpace.md),
                OmniProgressBar(
                  key: ValueKey('learn-track-progress-${track.id}'),
                  value: of == 0 ? 0 : done / of,
                  semanticLabel: '$done of $of lessons done',
                ),
                const SizedBox(height: OmniSpace.xs),
                Text(
                  count,
                  key: ValueKey('learn-track-count-${track.id}'),
                  style: OmniText.label.copyWith(color: palette.muted),
                ),
              ],
            ),
          ),
          Icon(OmniIcons.chevron, color: palette.muted),
        ],
      ),
    ),
  );
}

/// A round number, a tick once done, the accent ring for the current one.
class _StepBadge extends StatelessWidget {
  const _StepBadge({
    required this.text,
    this.done = false,
    this.current = false,
  });

  final String text;
  final bool done;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? palette.accent : palette.raised,
        border: current ? Border.all(color: palette.accent, width: 2) : null,
      ),
      child: done
          ? Icon(
              OmniIcons.check,
              size: OmniIconSize.boxGlyph,
              color: palette.onAccent,
            )
          : Text(
              text,
              style: OmniText.bodyStrong.copyWith(
                color: current ? palette.accent : palette.text,
              ),
            ),
    );
  }
}

/// One track: its lessons in order, with done and next marked.
class TrackPage extends ConsumerWidget {
  const TrackPage({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(learnListProvider);
    final track = list.value?.track(id);
    return ListPage(
      title: track?.title ?? 'Lessons',
      state: OmniLoad.of(
        list,
        isEmpty: (l) => l.track(id) == null,
        error: 'The lessons did not load.',
        onRetry: () => ref.invalidate(learnListProvider),
      ),
      empty: const OmniEmptyState(
        icon: Symbols.school_rounded,
        title: 'There is no such track',
      ),
      children: (context) {
        final all = list.requireValue;
        final t = all.track(id)!;
        final next = t.next;
        // A track taken first that is not finished yet, so the learner
        // knows this one leans on it.
        final before = [
          for (final a in t.after)
            if (all.track(a) case final b? when b.done < b.of) b,
        ];
        return [
          OmniBlock.item(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t.summary, style: OmniText.body),
                const SizedBox(height: OmniGap.item),
                OmniProgressBar(
                  value: t.of == 0 ? 0 : t.done / t.of,
                  semanticLabel: '${t.done} of ${t.of} lessons done',
                ),
                const SizedBox(height: OmniGap.text),
                Text(
                  '${t.done} of ${t.of} lessons done',
                  style: OmniText.captionOf(context),
                ),
              ],
            ),
          ),
          for (final b in before)
            OmniBanner.info(
              'This track builds on ${b.title}, which has '
              '${b.of - b.done} of its ${b.of} lessons still to do.',
              key: ValueKey('track-after-${b.id}'),
              actionLabel: 'Open ${b.title}',
              onAction: () => openTrack(context, b.id),
            ),
          if (next != null)
            OmniButton(
              key: const ValueKey('track-continue'),
              label: next.state == 'new' && t.done == 0
                  ? 'Start with lesson ${next.number}'
                  : 'Continue with lesson ${next.number}',
              icon: OmniIcons.play,
              onPressed: () => openLesson(context, next.id),
            ),
          OmniSection(
            title: 'Lessons',
            children: [
              OmniListGroup(
                children: [
                  for (final (i, l) in t.lessons.indexed)
                    _LessonRow(
                      lesson: l,
                      isNext: l.id == next?.id,
                      divider: i < t.lessons.length - 1,
                    ),
                ],
              ),
            ],
          ),
        ];
      },
    );
  }
}

class _LessonRow extends StatelessWidget {
  const _LessonRow({
    required this.lesson,
    required this.isNext,
    required this.divider,
  });

  final LessonSummary lesson;
  final bool isNext;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final l = lesson;
    final state = switch (l.state) {
      'done' => 'Done',
      'checked' => 'Checked, not done yet',
      'started' => 'Started',
      _ => null,
    };
    return OmniListRow(
      key: ValueKey('learn-lesson-${l.id}'),
      leading: _StepBadge(text: '${l.number}', done: l.isDone, current: isNext),
      title: l.title,
      subtitle: [
        if (isNext) 'Next',
        ?state,
        if (!l.simulates) 'Simulator lacks a part',
        if (!isNext && state == null && l.simulates) l.goal,
      ].join(' · '),
      subtitleLines: 2,
      valueColor: OmniPalette.of(context).accent,
      chevron: true,
      divider: divider,
      semanticLabel: [
        'Lesson ${l.number}, ${l.title}',
        if (l.isDone) 'done',
        if (isNext) 'next',
        ?state == null || l.isDone ? null : state.toLowerCase(),
        if (!l.simulates) 'the simulator lacks a part',
        if (!l.isDone && !isNext) l.goal,
      ].join(', '),
      onTap: () => openLesson(context, l.id),
    );
  }
}
