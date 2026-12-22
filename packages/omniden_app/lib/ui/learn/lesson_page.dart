/// One lesson, in its seven sections in order: Learn, Wire, Code,
/// Simulate, Build, Try it and Done. Every fact on it comes from the
/// engine's `learn.*` replies; the drawings come from the lesson's circuit.
///
/// The hero says how far the learner is and offers the one section to go
/// on with. A bar pinned under the page names the section on screen, opens
/// the list of sections to jump to, and moves on to the next one.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_sim/omniden_sim.dart' show boardById;

import '../../api/learn_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import '../workbench/workbench_list_page.dart' show OpenOnWorkbench;
import '../simulator/circuit_view.dart';
import '../simulator/sim_controller.dart';
import '../simulator/simulator_block.dart';
import '../tools/tool_providers.dart';
import 'illustrations/lesson_scene.dart';
import 'learn_data.dart';
import 'lesson_build.dart';
import 'lesson_code.dart';
import 'lesson_quiz.dart';
import 'lesson_text.dart';
import 'lesson_try.dart';

/// The seven sections, in order, as lessons/FORMAT.md names them.
enum LessonSection {
  learn('Learn', Symbols.school_rounded),
  wire('Wire', Symbols.cable_rounded),
  code('Code', Symbols.code_rounded),
  simulate('Simulate', Symbols.play_circle_rounded),
  build('Build', Symbols.developer_board_rounded),
  tryIt('Try it', Symbols.edit_note_rounded),
  done('Done', Symbols.task_alt_rounded);

  const LessonSection(this.title, this.icon);

  final String title;
  final IconData icon;

  static LessonSection? named(String name) {
    final n = name.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    return values
        .where(
          (s) =>
              s.title.toLowerCase().replaceAll(' ', '') == n ||
              s.name.toLowerCase() == n,
        )
        .firstOrNull;
  }
}

/// Scrolls [key]'s widget into view once it is built, so a check's
/// result shows where the learner is looking.
void revealSoon(GlobalKey key) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final ctx = key.currentContext;
    if (ctx != null && ctx.mounted) {
      Scrollable.ensureVisible(
        ctx,
        duration: OmniMotion.of(ctx),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    }
  });
}

/// Refreshes the lesson and the track list after a check or the quiz
/// changed the learner's progress.
void refreshLesson(WidgetRef ref, String id) {
  ref.invalidate(lessonProvider(id));
  ref.invalidate(learnListProvider);
}

/// Opens lesson [id] in place of the one on screen, for Next.
void openNextLesson(BuildContext context, String id) => Navigator.of(
  context,
).pushReplacement(MaterialPageRoute<void>(builder: (_) => LessonPage(id: id)));

/// Whether [s] has a step that passed: the check in the simulator or on
/// the board, every exercise, or the lesson marked done.
bool lessonSectionDone(LessonSection s, LessonView l) => switch (s) {
  LessonSection.simulate => l.simPassed,
  LessonSection.build => l.boardPassed,
  LessonSection.tryIt =>
    l.exercises.isNotEmpty && l.exercisesPassed.length == l.exercises.length,
  LessonSection.done => l.isDone,
  _ => false,
};

/// The section to go on with, of the [shown] ones, or null once the
/// lesson is done: Learn for a lesson not started, then the check, then
/// the exercises, then the quiz.
LessonSection? lessonResume(LessonView l, List<LessonSection> shown) {
  if (l.isDone) return null;
  if (l.state == 'new') return LessonSection.learn;
  if (l.simulates && !l.simPassed) return LessonSection.simulate;
  if (!l.simulates && !l.boardPassed && shown.contains(LessonSection.build)) {
    return LessonSection.build;
  }
  if (l.exercises.isNotEmpty && l.exercisesPassed.length < l.exercises.length) {
    return LessonSection.tryIt;
  }
  return LessonSection.done;
}

class LessonPage extends ConsumerWidget {
  const LessonPage({
    super.key,
    required this.id,
    this.section,
    this.go = false,
  });

  final String id;

  /// The section to open at, for a link.
  final LessonSection? section;

  /// Does [section]'s main step at once: Simulate runs the check, Code
  /// runs the sketch.
  final bool go;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lesson = ref.watch(lessonProvider(id));
    final l = lesson.value;
    if (l == null) {
      return DetailPage(
        title: 'Lesson',
        state: OmniLoad.of(
          lesson,
          error: 'This lesson did not load.',
          onRetry: () => ref.invalidate(lessonProvider(id)),
        ),
        children: (_) => const [],
      );
    }
    return _LessonBody(
      key: ValueKey('lesson-${l.id}'),
      lesson: l,
      section: section,
      go: go,
    );
  }
}

class _LessonBody extends ConsumerStatefulWidget {
  const _LessonBody({
    super.key,
    required this.lesson,
    this.section,
    this.go = false,
  });

  final LessonView lesson;
  final LessonSection? section;
  final bool go;

  @override
  ConsumerState<_LessonBody> createState() => _LessonBodyState();
}

class _LessonBodyState extends ConsumerState<_LessonBody> {
  final _scroll = ScrollController();
  final _keys = {for (final s in LessonSection.values) s: GlobalKey()};

  /// The section on screen, by its place in the shown sections.
  final _at = ValueNotifier(0);
  var _shown = <LessonSection>[];

  /// One run of the lesson's own circuit and program, shared by Wire and
  /// Simulate, so the step-through and the simulator draw the same thing.
  late final SimController _sim = SimController(
    SimSource(
      circuit: widget.lesson.circuit,
      hex: widget.lesson.lesson['hex'] as String?,
      sketch: widget.lesson.sketch,
      note: widget.lesson.simulates
          ? null
          : 'Runs without the ${widget.lesson.lacks}, which the simulator '
                'does not have yet.',
    ),
    host: ref.read(learnSimHostProvider),
  );

  /// The learner's own copy of the sketch, kept by the engine so it is
  /// there when they come back.
  late String? _edited = widget.lesson.mySketch();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_follow);
    if (widget.section case final s?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _jump(s));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _at.dispose();
    _sim.dispose();
    super.dispose();
  }

  /// Notes which section is on screen: the last one whose heading is in
  /// the top third of the page, or the last one once the page is at its
  /// end.
  void _follow() {
    if (!_scroll.hasClients || _shown.isEmpty) return;
    final pos = _scroll.position;
    final line = pos.pixels + pos.viewportDimension / 3;
    var at = 0;
    for (final (i, s) in _shown.indexed) {
      final box = _keys[s]!.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached) continue;
      final top = RenderAbstractViewport.of(box).getOffsetToReveal(box, 0);
      if (top.offset <= line) at = i;
    }
    if (pos.pixels >= pos.maxScrollExtent - 1) at = _shown.length - 1;
    _at.value = at;
  }

  Future<void> _jump(LessonSection s) async {
    // A section far down is not built yet; scroll towards it until it is.
    for (var i = 0; i < 20 && _keys[s]!.currentContext == null; i++) {
      if (!_scroll.hasClients) break;
      final pos = _scroll.position;
      if (pos.pixels >= pos.maxScrollExtent) break;
      _scroll.jumpTo((pos.pixels + 600).clamp(0, pos.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
    }
    // Drawings and text above can still settle after the first frames,
    // so the section is brought back to the top until the page is still,
    // unless the learner scrolls in between.
    double? placed;
    for (final wait in const [0, 250, 600, 1200]) {
      if (wait > 0) await Future<void>.delayed(Duration(milliseconds: wait));
      if (!mounted || !_scroll.hasClients) return;
      if (placed != null && (_scroll.position.pixels - placed).abs() > 1) {
        return;
      }
      final ctx = _keys[s]!.currentContext;
      if (ctx == null || !ctx.mounted) return;
      await Scrollable.ensureVisible(
        ctx,
        duration: wait == 0 ? OmniMotion.of(ctx) : Duration.zero,
        alignment: 0.02,
      );
      if (!_scroll.hasClients) return;
      placed = _scroll.position.pixels;
    }
  }

  /// Keeps the learner's copy in the engine, or puts the lesson's back.
  Future<void> _keep(String? code) async {
    setState(() => _edited = code);
    await callEngine(
      ref,
      LearnCalls.sketch,
      LearnCalls.sketchArgs(widget.lesson.id, source: code),
    );
  }

  LessonView get _l {
    // The page keeps its runs while the lesson reloads with new progress.
    return ref.watch(lessonProvider(widget.lesson.id)).value ?? widget.lesson;
  }

  @override
  Widget build(BuildContext context) {
    final l = _l;
    final canBuild = ref.watch(flashRouteProvider) != FlashRoute.none;
    final sections = [
      for (final s in LessonSection.values)
        if (s != LessonSection.build || canBuild) s,
    ];
    _shown = sections;
    return LessonSceneScope(
      lesson: l.id,
      board: l.board,
      circuit: l.circuit,
      child: DetailPage(
        title: l.title,
        controller: _scroll,
        hero: _LessonHero(lesson: l, sections: sections, onGo: _jump),
        bottom: ValueListenableBuilder(
          valueListenable: _at,
          builder: (context, at, _) => LessonSectionBar(
            lesson: l,
            sections: sections,
            at: at.clamp(0, sections.length - 1),
            onJump: _jump,
          ),
        ),
        children: (context) => [
          for (final (i, s) in sections.indexed)
            OmniBlock.section(
              key: _keys[s],
              child: OmniSection(
                key: ValueKey('lesson-section-${s.name}'),
                title: s.title,
                count: '${i + 1} of ${sections.length}',
                children: [
                  switch (s) {
                    LessonSection.learn => _LearnSection(lesson: l),
                    LessonSection.wire => _WireSection(
                      lesson: l,
                      sim: _sim,
                      stepAtOnce: widget.go && widget.section == s,
                    ),
                    LessonSection.code => LessonCodeSection(
                      lesson: l,
                      sim: _sim,
                      runAtOnce: widget.go && widget.section == s,
                      edited: _edited,
                      onEdited: _keep,
                    ),
                    LessonSection.simulate => _SimulateSection(
                      lesson: l,
                      edited: _edited,
                      checkAtOnce: widget.go && widget.section == s,
                      sim: _sim,
                      onBuild: canBuild
                          ? () => _jump(LessonSection.build)
                          : null,
                    ),
                    LessonSection.build => LessonBuildSection(lesson: l),
                    LessonSection.tryIt => LessonTrySection(lesson: l),
                    LessonSection.done => LessonDoneSection(lesson: l),
                  },
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Where the lesson sits, how far the learner is through its sections,
/// and the one thing to do next: the section to go on with, or the next
/// lesson once this one is done.
class _LessonHero extends ConsumerWidget {
  const _LessonHero({
    required this.lesson,
    required this.sections,
    required this.onGo,
  });

  final LessonView lesson;
  final List<LessonSection> sections;
  final ValueChanged<LessonSection> onGo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = lesson;
    final resume = lessonResume(l, sections);
    final step = resume == null ? sections.length : sections.indexOf(resume);
    final exercises = l.exercises.length;
    final passed = l.exercisesPassed.length;
    final facts = [
      'Lesson ${l.number} of ${l.trackTitle}',
      if (exercises > 0 && passed > 0) '$passed of $exercises exercises',
      if (l.quizScore case (final right, final of)) '$right of $of questions',
    ];
    final after = l.after;
    final afterTitle = after == null
        ? null
        : ref.watch(learnListProvider).value?.lessonById(after)?.title;
    return OmniHeroCard(
      key: const ValueKey('lesson-hero'),
      title: switch (l.state) {
        'done' => 'Done',
        'checked' => 'Check passed',
        'started' => 'Started',
        _ => 'Not started',
      },
      subtitle: facts.join(' · '),
      tone: l.isDone ? HeroTone.accent : HeroTone.plain,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OmniStepBar(
            key: const ValueKey('lesson-progress'),
            count: sections.length,
            current: (step + 1).clamp(1, sections.length),
          ),
          const SizedBox(height: OmniGap.item),
          if (resume != null)
            OmniButton(
              key: const ValueKey('lesson-resume'),
              label: l.state == 'new'
                  ? 'Start with ${resume.title}'
                  : 'Carry on at ${resume.title}',
              icon: OmniIcons.play,
              onPressed: () => onGo(resume),
            )
          else if (after != null)
            OmniButton(
              key: const ValueKey('lesson-hero-next'),
              label: afterTitle == null ? 'Next lesson' : 'Next: $afterTitle',
              icon: OmniIcons.chevron,
              onPressed: () => openNextLesson(context, after),
            ),
        ],
      ),
    );
  }
}

/// The bar pinned under a lesson: the section on screen and how far down
/// the seven it is, a tap to pick any section, and Next section.
class LessonSectionBar extends StatelessWidget {
  const LessonSectionBar({
    super.key,
    required this.lesson,
    required this.sections,
    required this.at,
    required this.onJump,
  });

  final LessonView lesson;
  final List<LessonSection> sections;
  final int at;
  final ValueChanged<LessonSection> onJump;

  Future<void> _pick(BuildContext context) async {
    final s = await showPickerSheet<LessonSection>(
      context,
      title: 'Sections',
      selected: sections[at],
      sections: [
        PickerSection([
          for (final (i, s) in sections.indexed)
            PickerItem(
              key: ValueKey('lesson-pick-${s.name}'),
              value: s,
              title: '${i + 1}. ${s.title}',
              icon: s.icon,
              subtitle: lessonSectionDone(s, lesson)
                  ? 'Done'
                  : lessonResume(lesson, sections) == s
                  ? 'Go on from here'
                  : null,
            ),
        ]),
      ],
    );
    if (s != null) onJump(s);
  }

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final here = sections[at];
    final next = at + 1 < sections.length ? sections[at + 1] : null;
    final radius = BorderRadius.circular(OmniRadii.card);
    return Material(
      key: const ValueKey('lesson-section-bar'),
      color: palette.card,
      borderRadius: radius,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label:
                  'Section ${at + 1} of ${sections.length}, ${here.title}. '
                  'Opens the list of sections',
              onTap: () => _pick(context),
              excludeSemantics: true,
              child: InkWell(
                key: const ValueKey('lesson-sections-open'),
                borderRadius: radius,
                onTap: () => _pick(context),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: OmniTarget.min),
                  child: Padding(
                    padding: OmniInset.row,
                    child: Row(
                      children: [
                        Icon(
                          here.icon,
                          size: OmniIconSize.standard,
                          color: palette.accent,
                        ),
                        const SizedBox(width: OmniGap.item),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                here.title,
                                key: const ValueKey('lesson-section-here'),
                                style: OmniText.bodyStrong.copyWith(
                                  color: palette.text,
                                ),
                              ),
                              Text(
                                '${at + 1} of ${sections.length} · all '
                                'sections',
                                style: OmniText.captionOf(context),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Symbols.expand_less_rounded,
                          size: OmniIconSize.control,
                          color: palette.muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (next != null)
            OmniIconAction(
              key: const ValueKey('lesson-section-next'),
              icon: Symbols.arrow_downward_rounded,
              label: 'Next section, ${next.title}',
              onPressed: () => onJump(next),
            ),
          const SizedBox(width: OmniGap.text),
        ],
      ),
    );
  }
}

/// A card that holds a section's body text.
class LessonCard extends StatelessWidget {
  const LessonCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => OmniCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0) const SizedBox(height: OmniGap.item),
          c,
        ],
      ],
    ),
  );
}

// ------------------------------------------------------------------ Learn

/// The board a lesson needs, as a learner would ask for it.
String lessonBoardName(String board) =>
    '${boardById(board)?.name ?? board} board';

/// The Learn subsection of habits from real building, lessons/FORMAT.md.
const goodPracticeHeading = 'Good practice';

class _LearnSection extends ConsumerWidget {
  const _LearnSection({required this.lesson});

  final LessonView lesson;

  Future<void> _toggle(WidgetRef ref, LessonPartView p) async {
    final kind = p.kind;
    if (kind == null) return;
    final r = await callEngine(
      ref,
      LearnCalls.kit,
      p.have == true
          ? LearnCalls.kitArgs(missing: [kind])
          : LearnCalls.kitArgs(have: [kind]),
    );
    if (r['ok'] == true) ref.invalidate(lessonProvider(lesson.id));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = lesson;
    final palette = OmniPalette.of(context);
    final parts = markdownParts(l.sections['Learn'] ?? '');
    final deeper = parts.where((p) => p.heading == 'The deeper idea').toList();
    final good = parts.where((p) => p.heading == goodPracticeHeading).toList();
    final front = parts
        .where(
          (p) =>
              p.heading != 'The deeper idea' &&
              p.heading != goodPracticeHeading,
        )
        .toList();
    final missing = l.parts.where((p) => p.have == false).length;
    return OmniFlow(
      children: [
        if (l.safety case final s?)
          OmniBanner.warning(s, key: const ValueKey('lesson-safety')),
        OmniCard(
          title: 'The goal',
          child: Text(
            l.goal,
            key: const ValueKey('lesson-goal'),
            style: OmniText.heading.copyWith(color: palette.text),
          ),
        ),
        OmniCard(
          key: const ValueKey('lesson-parts'),
          title: 'What you need',
          trailing: l.parts.isEmpty
              ? null
              : Text(
                  missing == 0 ? 'You have them all' : '$missing missing',
                  style: OmniText.captionOf(context),
                ),
          child: OmniListGroup.collection(
            children: [
              OmniListRow(
                icon: OmniIcons.board,
                title: lessonBoardName(l.board),
                subtitle: 'And its USB cable',
              ),
              for (final (i, p) in l.parts.indexed)
                OmniListRow(
                  key: ValueKey('lesson-part-$i'),
                  icon: OmniIcons.handyman,
                  title: p.count > 1 ? '${p.count} x ${p.name}' : p.name,
                  subtitle: switch (p.have) {
                    true => 'You have it. Tap if you do not',
                    false => 'Missing. Tap when you have one',
                    null => null,
                  },
                  value: switch (p.have) {
                    true => 'Have',
                    false => 'Missing',
                    null => null,
                  },
                  valueColor: p.have == false ? palette.warn : palette.accent,
                  onTap: p.kind == null ? null : () => _toggle(ref, p),
                ),
            ],
          ),
        ),
        LessonCard(
          children: [
            for (final p in front) ...[
              if (p.heading case final h?)
                Semantics(
                  header: true,
                  child: Text(
                    h,
                    style: OmniText.heading.copyWith(color: palette.text),
                  ),
                ),
              if (p.body.isNotEmpty) LessonMarkdown(p.body),
            ],
          ],
        ),
        // The habits this lesson is where a learner meets, in front and in
        // a card of their own, so they read as what to do, not as theory.
        for (final p in good)
          OmniCard(
            key: const ValueKey('lesson-good-practice'),
            title: goodPracticeHeading,
            trailing: Icon(
              Symbols.verified_rounded,
              size: OmniIconSize.control,
              color: palette.accent,
            ),
            child: LessonMarkdown(p.body),
          ),
        if (deeper.isNotEmpty || l.datasheet != null)
          OmniDisclosure(
            key: const ValueKey('lesson-deeper'),
            icon: Symbols.lightbulb_rounded,
            title: 'The deeper idea',
            summary: l.datasheet == null
                ? 'More on how it works'
                : 'More on how it works, and the datasheet',
            children: [
              Padding(
                padding: OmniInset.card.copyWith(top: 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final p in deeper) LessonMarkdown(p.body),
                    if (l.datasheet case final d?) ...[
                      const SizedBox(height: OmniGap.item),
                      Text('Read in the datasheet', style: OmniText.bodyStrong),
                      const SizedBox(height: OmniGap.text),
                      Text(
                        d,
                        key: const ValueKey('lesson-datasheet'),
                        style: OmniText.body,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
      ],
    );
  }
}

// ------------------------------------------------------------------- Wire

class _WireSection extends ConsumerStatefulWidget {
  const _WireSection({
    required this.lesson,
    required this.sim,
    this.stepAtOnce = false,
  });

  final LessonView lesson;
  final SimController sim;

  /// Lights the first step and shows the drawings, for a link.
  final bool stepAtOnce;

  @override
  ConsumerState<_WireSection> createState() => _WireSectionState();
}

class _WireSectionState extends ConsumerState<_WireSection> {
  /// The step lit, or null for every wire at once.
  int? _step;
  final _drawings = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.stepAtOnce) {
      // After the page has settled on the section.
      Future<void>.delayed(const Duration(milliseconds: 2300), () async {
        if (!mounted) return;
        final w = await ref.read(
          lessonWiringProvider((id: widget.lesson.id, exercise: null)).future,
        );
        if (!mounted || w.steps.isEmpty) return;
        _show(0, w.steps);
        final ctx = _drawings.currentContext;
        if (ctx != null && ctx.mounted) {
          await Scrollable.ensureVisible(
            ctx,
            duration: OmniMotion.of(ctx),
            alignment: 0.02,
          );
        }
      });
    }
  }

  void _show(int? step, List<WireStepView> steps) {
    setState(() => _step = step);
    widget.sim.light(step == null ? const [] : steps[step].pins);
  }

  /// Back and Next under the breadboard, so the wire lit by Next is in
  /// view when it is tapped.
  Widget _stepper(List<WireStepView> steps) => OmniActionBar(
    secondary: _step == null
        ? null
        : OmniButton.ghost(
            key: const ValueKey('lesson-wire-back'),
            label: 'Back',
            onPressed: () => _show(_step == 0 ? null : _step! - 1, steps),
          ),
    primary: OmniButton(
      key: const ValueKey('lesson-wire-next'),
      label: _step == null
          ? 'Wire it step by step'
          : _step == steps.length - 1
          ? 'Show all'
          : 'Next wire',
      onPressed: () => _show(
        _step == null
            ? 0
            : _step == steps.length - 1
            ? null
            : _step! + 1,
        steps,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = widget.lesson;
    final wiring = ref.watch(lessonWiringProvider((id: l.id, exercise: null)));
    final c = widget.sim;
    final steps = wiring.value?.steps ?? const <WireStepView>[];
    final palette = OmniPalette.of(context);
    final wide = OmniWidth.of(context) != OmniWidth.compact;
    final lit = _step;
    // Each drawing gets the card's whole width, one above the other: side
    // by side on a tablet they came out half as big, with holes too small
    // to read.
    Widget view(CircuitViewKind kind) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          kind == CircuitViewKind.breadboard ? 'Breadboard' : 'Schematic',
          style: OmniText.label.copyWith(color: palette.muted),
        ),
        const SizedBox(height: OmniGap.inline),
        if (kind == CircuitViewKind.breadboard && lit != null)
          // The step's number on its picture, as a build guide numbers
          // each photo.
          Stack(
            children: [
              // The circuit as built so far: the wires of steps 1 to n.
              CircuitView(
                controller: c,
                kind: kind,
                maxHeight: wide ? 0.6 : 0.36,
                builtNets: c.netsOf([
                  for (final s in steps.take(lit + 1)) ...s.pins,
                ]),
              ),
              Positioned(
                left: OmniSpace.sm,
                top: OmniSpace.sm,
                child: ExcludeSemantics(
                  child: Container(
                    key: ValueKey('lesson-wire-badge-${lit + 1}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: OmniSpace.md,
                      vertical: OmniSpace.xs,
                    ),
                    decoration: OmniDepth.surface(
                      color: palette.accent,
                      radius: BorderRadius.circular(OmniRadii.button),
                    ),
                    child: Text(
                      'Step ${lit + 1}',
                      style: OmniText.label.copyWith(color: palette.onAccent),
                    ),
                  ),
                ),
              ),
            ],
          )
        else
          CircuitView(controller: c, kind: kind, maxHeight: wide ? 0.6 : 0.36),
      ],
    );
    final caption = Semantics(
      liveRegion: true,
      child: Text(
        lit == null || lit >= steps.length
            ? steps.isEmpty
                  ? 'Every wire'
                  : 'Every wire. Wire it step by step to light one at a '
                        'time.'
            : 'Step ${lit + 1} of ${steps.length}: ${steps[lit].line}',
        key: const ValueKey('lesson-wire-lit'),
        style: OmniText.bodyStrong.copyWith(
          color: lit == null ? palette.text : palette.accent,
        ),
      ),
    );
    return OmniFlow(
      children: [
        LessonCard(children: [LessonMarkdown(l.sections['Wire'] ?? '')]),
        if (!l.simulates)
          OmniBanner.info(
            'The drawings leave out the ${l.lacks}, which the simulator '
            'does not have yet. Wire it as the steps above say.',
            key: const ValueKey('lesson-wire-lacks'),
          ),
        for (final p in wiring.value?.problems ?? const <String>[])
          OmniBanner.warning(p),
        if (wiring.hasError)
          OmniBanner.error(
            'The wiring steps did not load.',
            actionLabel: 'Try again',
            onAction: () => ref.invalidate(
              lessonWiringProvider((id: l.id, exercise: null)),
            ),
          ),
        if (!c.load.ok)
          OmniBanner.warning(c.error ?? 'This circuit did not load.')
        else
          OmniCard(
            key: _drawings,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                caption,
                if (steps.length > 1) ...[
                  const SizedBox(height: OmniGap.inline),
                  // Every step's number, to go straight to its picture.
                  OmniChipRow.wraps(
                    children: [
                      for (final (i, _) in steps.indexed)
                        OmniFilterChip(
                          key: ValueKey('lesson-wire-chip-${i + 1}'),
                          label: '${i + 1}',
                          selected: lit == i,
                          onTap: () => _show(lit == i ? null : i, steps),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: OmniGap.item),
                view(CircuitViewKind.breadboard),
                if (steps.isNotEmpty) ...[
                  const SizedBox(height: OmniGap.item),
                  _stepper(steps),
                ],
                const SizedBox(height: OmniGap.field),
                view(CircuitViewKind.schematic),
              ],
            ),
          ),
        if (wiring.hasValue && steps.isEmpty)
          Text(
            'Nothing to wire: this lesson uses the board alone.',
            key: const ValueKey('lesson-wire-none'),
            style: OmniText.captionOf(context),
          ),
        if (steps.isNotEmpty)
          OmniCard(
            key: const ValueKey('lesson-wire-steps'),
            title: 'Every wire, in order',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, s) in steps.indexed)
                  _WireLine(
                    key: ValueKey('lesson-wire-step-$i'),
                    n: i + 1,
                    line: s.line,
                    lit: _step == i,
                    dim: _step != null && _step != i,
                    onTap: () => _show(_step == i ? null : i, steps),
                  ),
              ],
            ),
          ),
        if (c.load.ok)
          OpenOnWorkbench(
            key: const ValueKey('lesson-wire-workbench'),
            args: () => {'lesson': l.id},
          ),
      ],
    );
  }
}

class _WireLine extends StatelessWidget {
  const _WireLine({
    super.key,
    required this.n,
    required this.line,
    required this.lit,
    required this.dim,
    required this.onTap,
  });

  final int n;
  final String line;
  final bool lit;
  final bool dim;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    return Semantics(
      button: true,
      selected: lit,
      label: 'Wire $n: $line',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(OmniRadii.field),
        child: AnimatedContainer(
          duration: OmniMotion.of(context, OmniMotion.fast),
          constraints: const BoxConstraints(minHeight: OmniTarget.min),
          padding: const EdgeInsets.symmetric(
            horizontal: OmniSpace.md,
            vertical: OmniSpace.sm,
          ),
          decoration: BoxDecoration(
            color: lit ? palette.accentSoft : null,
            borderRadius: BorderRadius.circular(OmniRadii.field),
          ),
          child: ExcludeSemantics(
            child: Row(
              children: [
                SizedBox(
                  width: OmniSpace.xxl,
                  child: Text(
                    '$n',
                    style: OmniText.bodyStrong.copyWith(
                      color: lit ? palette.onAccentSoft : palette.muted,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    line,
                    style: (lit ? OmniText.bodyStrong : OmniText.bodyLarge)
                        .copyWith(
                          color: lit
                              ? palette.onAccentSoft
                              : dim
                              ? palette.muted
                              : palette.text,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- Simulate

class _SimulateSection extends ConsumerStatefulWidget {
  const _SimulateSection({
    required this.lesson,
    this.edited,
    this.checkAtOnce = false,
    required this.sim,
    required this.onBuild,
  });

  final LessonView lesson;

  /// The learner's edited sketch from the Code section, which Check checks
  /// in place of the lesson's own, or null while it is the lesson's.
  final String? edited;
  final SimController sim;
  final VoidCallback? onBuild;
  final bool checkAtOnce;

  @override
  ConsumerState<_SimulateSection> createState() => _SimulateSectionState();
}

class _SimulateSectionState extends ConsumerState<_SimulateSection> {
  CheckView? _result;

  /// The code [_result] came from: the learner's edit, or null for the
  /// lesson's own.
  String? _resultOf;
  var _checking = false;
  final _resultKey = GlobalKey();

  @override
  void didUpdateWidget(_SimulateSection old) {
    super.didUpdateWidget(old);
    // A result for other code no longer says anything about this code.
    if (old.edited != widget.edited && _resultOf != widget.edited) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _resultOf != widget.edited) {
          setState(() => _result = null);
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.checkAtOnce && widget.lesson.simulates) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_check());
      });
    }
  }

  Future<void> _check() async {
    final code = widget.edited;
    setState(() => _checking = true);
    final r = await callEngine(
      ref,
      LearnCalls.verify,
      LearnCalls.verifyArgs(widget.lesson.id, source: code),
    );
    if (!mounted) return;
    setState(() {
      _checking = false;
      // The learner edited again while it ran: this result is for old code.
      final current = code == widget.edited;
      _result = r['ok'] == true && current ? CheckView(r) : null;
      _resultOf = code;
    });
    revealSoon(_resultKey);
    if (r['ok'] == true) refreshLesson(ref, widget.lesson.id);
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lesson;
    final edited = widget.edited != null;
    return OmniFlow(
      children: [
        if (!l.simulates)
          OmniBanner.info(
            'The simulator has no ${l.lacks} yet, so this lesson\'s check '
            'runs only on the real board. The rest of the circuit still runs '
            'here.',
            key: const ValueKey('lesson-sim-lacks'),
            actionLabel: widget.onBuild == null ? null : 'Go to Build',
            onAction: widget.onBuild,
          ),
        LessonCard(children: [LessonMarkdown(l.sections['Simulate'] ?? '')]),
        OmniBlock.item(
          child: SimulatorBlock(
            controller: widget.sim,
            title: 'The lesson\'s circuit',
          ),
        ),
        if (l.simulates) ...[
          // Says which code Check runs. It stays in place and only its words
          // change, so a result below never moves.
          Text(
            edited
                ? 'Checking your edited code, from the Code section. Use the '
                      'lesson\'s code there to check the lesson\'s own.'
                : 'Checks the lesson\'s own code.',
            key: const ValueKey('lesson-check-which'),
            style: OmniText.captionOf(context),
          ),
          OmniButton(
            key: const ValueKey('lesson-check'),
            label: _checking
                ? 'Checking…'
                : edited
                ? 'Check my code'
                : 'Check',
            icon: OmniIcons.check,
            onPressed: _checking ? null : _check,
          ),
        ],
        if (_result case final r?)
          OmniBlock.item(
            key: _resultKey,
            child: CheckResultCard(
              result: r,
              key: const ValueKey('lesson-result'),
            ),
          )
        else if (l.simPassed && !edited)
          Text('This check passed before.', style: OmniText.captionOf(context)),
        OpenOnWorkbench(
          key: const ValueKey('lesson-sim-workbench'),
          args: () => {'lesson': l.id},
        ),
      ],
    );
  }
}

/// What a check found: passed, or each thing that did not hold, in plain
/// words.
class CheckResultCard extends StatelessWidget {
  const CheckResultCard({super.key, required this.result});

  final CheckView result;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final r = result;
    if (r.passed == null) {
      return OmniBanner.info(
        [?r.skipped, ...r.todo].join(' '),
        key: const ValueKey('check-waiting'),
      );
    }
    final passed = r.passed!;
    final failed = r.lines.where((x) => !x.ok).toList();
    return Container(
      key: ValueKey(passed ? 'check-passed' : 'check-failed'),
      decoration: OmniDepth.surface(
        color: passed ? palette.accentSoft : palette.badSoft,
        radius: BorderRadius.circular(OmniRadii.card),
      ),
      padding: OmniInset.card,
      child: Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  passed ? OmniIcons.check : OmniIcons.warning,
                  color: passed ? palette.onAccentSoft : palette.bad,
                ),
                const SizedBox(width: OmniGap.inline),
                Expanded(
                  child: Text(
                    passed ? 'It works' : 'Not yet',
                    style: OmniText.heading.copyWith(
                      color: passed ? palette.onAccentSoft : palette.text,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: OmniGap.inline),
            if (passed)
              Text(
                r.lines.length == 1
                    ? 'The check held: ${r.lines.single.want}.'
                    : 'All ${r.lines.length} checks held.',
                style: OmniText.body.copyWith(color: palette.onAccentSoft),
              )
            else
              for (final x in failed)
                Padding(
                  padding: const EdgeInsets.only(top: OmniGap.text),
                  child: Text(
                    'Expected ${x.want}, but ${x.got}.',
                    style: OmniText.body.copyWith(color: palette.text),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
