/// The Code section: the lines that matter with what they do, the whole
/// sketch coloured with those lines marked, an editor, and Run. The
/// lesson's own sketch runs as compiled; an edited one runs on the offline
/// interpreter on the simulated board.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omniden_engine/omniden_engine.dart' show codeBlockPins;

import '../design/design.dart';
import '../simulator/circuit_view.dart';
import '../simulator/sim_controller.dart';
import '../simulator/simulator_block.dart';
import 'code_view.dart';
import 'learn_data.dart';
import 'lesson_page.dart' show revealSoon;
import 'lesson_text.dart';

/// What an interpreted run says it leaves out.
const interpreterNote =
    'Runs your code on the offline interpreter: the same number sizes as '
    'the board, with close but not exact timing.';

/// Opens the editor on [code]. Returns the edited code, or null when the
/// learner backs out.
Future<String?> editSketch(
  BuildContext context, {
  required String code,
  required String original,
  String title = 'Edit the sketch',
  String resetLabel = lessonCodeReset,
}) => Navigator.of(context).push<String>(
  MaterialPageRoute(
    builder: (_) => SketchEditorPage(
      code: code,
      original: original,
      title: title,
      resetLabel: resetLabel,
    ),
  ),
);

/// What the editor's reset says on a lesson.
const lessonCodeReset = 'Go back to the lesson\'s code';

class LessonCodeSection extends ConsumerStatefulWidget {
  const LessonCodeSection({
    super.key,
    required this.lesson,
    required this.edited,
    required this.onEdited,
    this.runAtOnce = false,
    this.sim,
  });

  final LessonView lesson;

  /// The lesson's own circuit, shared with Wire and Simulate, on which a
  /// tap on an explained block lights the pins it uses.
  final SimController? sim;

  /// Runs the sketch as soon as the section is built, for a link.
  final bool runAtOnce;

  /// The learner's copy, or null while it is the lesson's own.
  final String? edited;
  final ValueChanged<String?> onEdited;

  @override
  ConsumerState<LessonCodeSection> createState() => _LessonCodeSectionState();
}

class _LessonCodeSectionState extends ConsumerState<LessonCodeSection> {
  SimController? _run;

  /// The explained block whose pins are lit, by its place, or null.
  int? _linked;
  final _runKey = GlobalKey();
  final _errorKey = GlobalKey();

  String get _code => widget.edited ?? widget.lesson.sketch;

  @override
  void initState() {
    super.initState();
    if (widget.runAtOnce) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _start();
      });
    }
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _stop() {
    _run?.removeListener(_onRun);
    _run?.dispose();
    _run = null;
  }

  Future<void> _edit() async {
    final code = await editSketch(
      context,
      code: _code,
      original: widget.lesson.sketch,
    );
    if (code == null || !mounted) return;
    setState(_stop);
    widget.onEdited(code == widget.lesson.sketch ? null : code);
  }

  void _start() {
    _stop();
    final edited = widget.edited != null;
    final c = SimController(
      SimSource(
        circuit: widget.lesson.circuit,
        // The lesson's own sketch runs as the board would run it.
        hex: edited ? null : widget.lesson.lesson['hex'] as String?,
        sketch: _code,
        note: edited ? interpreterNote : null,
      ),
      host: ref.read(learnSimHostProvider),
    );
    c.addListener(_onRun);
    setState(() => _run = c);
    revealSoon(_runKey);
  }

  /// The run whose error has been brought into view.
  SimController? _shownError;

  void _onRun() {
    if (!mounted) return;
    setState(() {});
    // A sketch that does not run says so where the learner is looking.
    if (_run case final c? when c.sketchProblem != null && _shownError != c) {
      _shownError = c;
      revealSoon(_errorKey);
    }
  }

  /// An explained block as a tap: it lights the pins the block uses on the
  /// lesson's breadboard, drawn under it, and a second tap lets go.
  Widget _linkBlock(List<String> code, int index, Widget block) {
    final sim = widget.sim!;
    final pins = codeBlockPins(_code, code, widget.lesson.board);
    final on = _linked == index;
    final names = [for (final p in pins) p.substring('board.'.length)];
    void toggle() {
      setState(() => _linked = on ? null : index);
      sim.light(on ? const [] : pins);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          key: ValueKey('code-link-$index'),
          behavior: HitTestBehavior.translucent,
          onTap: pins.isEmpty ? null : toggle,
          child: block,
        ),
        if (pins.isNotEmpty) ...[
          const SizedBox(height: OmniGap.text),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OmniButton.ghost(
              key: ValueKey('code-link-note-$index'),
              expand: false,
              icon: on ? OmniIcons.close : OmniIcons.board,
              label: on
                  ? 'Lit on the circuit: ${names.join(', ')}'
                  : 'Show ${names.join(', ')} on the circuit',
              onPressed: toggle,
            ),
          ),
        ],
        if (on && sim.load.ok) ...[
          const SizedBox(height: OmniGap.inline),
          CircuitView(
            key: ValueKey('code-link-view-$index'),
            controller: sim,
            kind: CircuitViewKind.breadboard,
            maxHeight: 0.3,
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lesson;
    final markdown = l.sections['Code'] ?? '';
    final keyLines = keyLineNumbers(_code, codeBlocksIn(markdown));
    final problem = _run?.sketchProblem;
    final edited = widget.edited != null;
    return OmniFlow(
      children: [
        OmniCard(
          child: LessonMarkdown(
            markdown,
            sketch: _code,
            codeBlock: widget.sim == null ? null : _linkBlock,
          ),
        ),
        if (edited)
          OmniBanner.info(
            'This is your edited sketch. It is kept for when you come back.',
            key: const ValueKey('code-edited'),
            actionLabel: 'Use the lesson\'s code',
            onAction: () {
              setState(_stop);
              widget.onEdited(null);
            },
          ),
        OmniCard(
          key: const ValueKey('lesson-sketch'),
          title: edited ? 'Your edited sketch' : 'The whole sketch',
          // The note sits under the title, not beside it, so large text
          // never squeezes the title into a word a line.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (keyLines.isNotEmpty) ...[
                Text(
                  'Explained lines marked',
                  key: const ValueKey('lesson-sketch-note'),
                  style: OmniText.captionOf(context),
                ),
                const SizedBox(height: OmniGap.inline),
              ],
              SketchCodeView(
                source: _code,
                highlight: keyLines,
                errorLine: problem != null && problem.line > 0
                    ? problem.line
                    : null,
              ),
            ],
          ),
        ),
        if (problem case final p?)
          OmniBlock.item(
            key: _errorKey,
            child: OmniBanner.error(
              p.describe,
              key: const ValueKey('code-error'),
              actionLabel: 'Edit',
              onAction: _edit,
            ),
          ),
        OmniActionBar(
          secondary: OmniButton.ghost(
            key: const ValueKey('code-edit'),
            label: 'Edit',
            icon: OmniIcons.edit,
            onPressed: _edit,
          ),
          primary: OmniButton(
            key: const ValueKey('code-run'),
            label: edited ? 'Run my code' : 'Run',
            icon: OmniIcons.play,
            onPressed: _start,
          ),
        ),
        // A sketch that cannot run shows its error, not a board that
        // never starts.
        if (_run case final c? when problem == null)
          OmniBlock.item(
            key: _runKey,
            child: SimulatorBlock(
              key: ValueKey(c),
              controller: c,
              autoRun: true,
              title: edited ? 'Your code' : 'The lesson\'s code',
            ),
          ),
      ],
    );
  }
}

/// The sketch editor: the whole sketch, coloured as it is typed, with
/// Reset back to the lesson's code and Done. Back with changes not taken
/// asks first.
class SketchEditorPage extends StatefulWidget {
  const SketchEditorPage({
    super.key,
    required this.code,
    required this.original,
    this.title = 'Edit the sketch',
    this.resetLabel = lessonCodeReset,
  });

  final String code;
  final String original;
  final String title;

  /// What Reset goes back to, in words.
  final String resetLabel;

  @override
  State<SketchEditorPage> createState() => _SketchEditorPageState();
}

class _SketchEditorPageState extends State<SketchEditorPage> {
  late final _text = SketchEditingController(text: widget.code)
    ..addListener(_changed);
  var _dirty = false;

  void _changed() {
    final dirty = _text.text != widget.code;
    if (dirty != _dirty) setState(() => _dirty = dirty);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    return EditorPage(
      title: widget.title,
      dirty: _dirty,
      discardWhat: 'the sketch',
      primaryLabel: 'Done',
      primaryKey: const ValueKey('editor-done'),
      onPrimary: () => Navigator.of(context).pop(_text.text),
      secondaryLabel: 'Cancel',
      secondaryKey: const ValueKey('editor-cancel'),
      onSecondary: () => Navigator.of(context).maybePop(),
      actions: [
        OmniIconAction(
          key: const ValueKey('editor-reset'),
          icon: OmniIcons.retry,
          label: widget.resetLabel,
          onPressed: () => _text.text = widget.original,
        ),
      ],
      canvas: (context) => Padding(
        padding: OmniInset.pagePadding(context)
            .copyWith(top: OmniGap.pageTop, bottom: OmniGap.item),
        child: Container(
          decoration: OmniDepth.surface(
            color: palette.raised,
            radius: BorderRadius.circular(OmniRadii.field),
          ),
          padding: OmniInset.card,
          child: TextField(
            key: const ValueKey('editor-text'),
            controller: _text,
            maxLines: null,
            expands: true,
            keyboardType: TextInputType.multiline,
            autocorrect: false,
            enableSuggestions: false,
            smartQuotesType: SmartQuotesType.disabled,
            smartDashesType: SmartDashesType.disabled,
            textAlignVertical: TextAlignVertical.top,
            style: codeStyle(context),
            decoration: InputDecoration(
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              isCollapsed: true,
              semanticCounterText: '',
              hintText: 'The sketch',
              hintStyle: codeStyle(context).copyWith(color: palette.muted),
            ),
          ),
        ),
      ),
    );
  }
}
