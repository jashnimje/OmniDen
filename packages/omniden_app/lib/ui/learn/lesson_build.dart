/// Build: put the lesson on the real board through the engine's flasher,
/// the same port list, warning and progress the sample programs use, then
/// run the lesson's check on the board. Not shown on iOS, which has no USB
/// serial.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/learn_calls.dart';
import '../../api/screen_calls.dart';
import '../../state/providers.dart';
import '../boards/firmware_sheet.dart';
import '../design/design.dart';
import 'learn_data.dart';
import 'lesson_page.dart';
import 'lesson_text.dart';

/// Whether the engine's flasher can write a lesson for [board]: the Uno and
/// the Nano, as `learn.flash` takes.
bool lessonFlashes(String board) => board == 'uno' || board == 'nano';

class LessonBuildSection extends StatelessWidget {
  const LessonBuildSection({super.key, required this.lesson});

  final LessonView lesson;

  @override
  Widget build(BuildContext context) {
    final l = lesson;
    return OmniFlow(
      children: [
        LessonCard(children: [LessonMarkdown(l.sections['Build'] ?? '')]),
        if (lessonFlashes(l.board))
          OmniButton(
            key: const ValueKey('lesson-install'),
            label: 'Install on board',
            icon: OmniIcons.upload,
            onPressed: () => showLessonBuildSheet(context, lesson: l),
          )
        else
          OmniBanner.info(
            'The app writes programs to the Uno and Nano only. Upload this '
            'sketch to the ${lessonBoardName(l.board)} from a computer, as the '
            'steps above say.',
            key: const ValueKey('lesson-install-elsewhere'),
          ),
        if (l.boardPassed)
          Text(
            'This check passed on the board.',
            key: const ValueKey('lesson-board-passed'),
            style: OmniText.captionOf(context),
          ),
      ],
    );
  }
}

/// Installs [lesson] on a board and checks it there. Offers to put Omni
/// Den's own program back after.
Future<void> showLessonBuildSheet(
  BuildContext context, {
  required LessonView lesson,
}) async {
  final putBack = await SheetTemplate.show<bool>(
    context,
    builder: (_) => LessonBuildSheet(lesson: lesson),
  );
  if (putBack == true && context.mounted) await showFirmwareSheet(context);
}

enum _Step { choosing, writing, written, checking, checked, failed }

class LessonBuildSheet extends ConsumerStatefulWidget {
  const LessonBuildSheet({super.key, required this.lesson});

  final LessonView lesson;

  @override
  ConsumerState<LessonBuildSheet> createState() => _LessonBuildSheetState();
}

class _LessonBuildSheetState extends ConsumerState<LessonBuildSheet> {
  List<String>? _ports;
  String? _port;
  var _step = _Step.choosing;
  String _stage = '';
  double? _progress;
  String? _error;
  CheckView? _result;
  final _reading = TextEditingController();
  StreamSubscription<Map<String, Object?>>? _events;

  LessonView get _l => widget.lesson;
  String get _kind => _l.checkKind;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  @override
  void dispose() {
    unawaited(_events?.cancel());
    _reading.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    setState(() => _ports = null);
    final r = await ref.read(engineClientProvider).call(BoardCalls.ports);
    if (!mounted) return;
    final ports = [for (final p in (r['ports'] as List? ?? const [])) '$p'];
    setState(() {
      _ports = ports;
      _port = ports.length == 1 ? ports.single : _port;
    });
  }

  Future<void> _install() async {
    final ok = await confirm(
      context,
      title: 'Put "${_l.title}" on the board?',
      body:
          'It replaces what the board runs now, Omni Den\'s program too. '
          'Until Omni Den is put back, the board does not answer Omni Den; '
          'Put Omni Den back writes it again, and the board keeps its place '
          'in your home. Keep the cable in until it says done.',
      action: 'Install on board',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final engine = ref.read(engineClientProvider);
    setState(() {
      _step = _Step.writing;
      _stage = 'Connecting';
      _progress = null;
      _error = null;
    });
    await _events?.cancel();
    _events = engine.events
        .where((e) => e['event'] == 'board.flashProgress' && e['port'] == _port)
        .listen((e) {
          if (!mounted) return;
          setState(() {
            _stage = '${e['stage']}';
            _progress = e['stage'] == 'Writing'
                ? (e['done'] as num? ?? 0).toDouble()
                : null;
          });
        });
    final r = await engine.call(LearnCalls.flash, {'id': _l.id, 'port': _port});
    if (!mounted) return;
    setState(() {
      if (r['ok'] == true) {
        _step = _Step.written;
      } else {
        _step = _Step.failed;
        _error = errorMessage(r);
      }
    });
  }

  Future<void> _check({bool? seen}) async {
    final reading = num.tryParse(_reading.text.trim());
    if (_kind == 'meter' && reading == null) {
      setState(
        () => _error = 'Give the meter reading as a number, such as 14.2.',
      );
      return;
    }
    setState(() {
      _step = _Step.checking;
      _error = null;
    });
    final r = await callEngine(
      ref,
      LearnCalls.verify,
      LearnCalls.verifyArgs(
        _l.id,
        port: _kind == 'serial' || _kind == 'plot' ? _port : null,
        reading: _kind == 'meter' ? reading : null,
        seen: seen,
      ),
    );
    if (!mounted) return;
    setState(() {
      _step = r['ok'] == true ? _Step.checked : _Step.written;
      _result = r['ok'] == true ? CheckView(r) : null;
    });
    if (r['ok'] == true) refreshLesson(ref, _l.id);
  }

  @override
  Widget build(BuildContext context) {
    final ports = _ports;
    final written = _step.index >= _Step.written.index && _step != _Step.failed;
    final prompt = _l.check['prompt'] as String?;
    final boardKind = _l.board == 'nano' ? 'Nano' : 'Uno';
    final noBoard = ports != null && ports.isEmpty;
    final passed = _result?.passed == true;
    // A pin or manual check asks what the learner saw, until it passes:
    // then, as for every check, the next step is putting Omni Den back.
    final asksSeen = (_kind == 'pin' || _kind == 'manual') && !passed;
    return SheetTemplate(
      title: written ? 'Check it on the board' : 'Put the lesson on the board',
      subtitle: written
          ? _l.title
          : '${_l.title}, to the $boardKind. It replaces Omni Den\'s program '
                'until you put it back.',
      state: OmniLoad.flags(loading: ports == null),
      primaryLabel: switch (_step) {
        _Step.choosing || _Step.failed => 'Install on board',
        _Step.writing => 'Working…',
        _Step.checking => 'Checking…',
        _ when asksSeen => 'I saw it',
        _ when written && passed => 'Put Omni Den back',
        _ => 'Check on the board',
      },
      primaryKey: ValueKey(written ? 'lesson-board-check' : 'lesson-flash-go'),
      onPrimary: switch (_step) {
        _Step.writing || _Step.checking => null,
        _Step.choosing || _Step.failed => _port == null ? null : _install,
        _ when passed => () => Navigator.of(context).pop(true),
        _ when asksSeen => () => _check(seen: true),
        _ => _check,
      },
      secondaryLabel: written
          ? (asksSeen ? 'I did not see it' : 'Keep the lesson on it')
          : null,
      onSecondary: written
          ? (asksSeen
                ? () => _check(seen: false)
                : () => Navigator.of(context).pop(false))
          : null,
      missing: _port == null && !written
          ? noBoard
                ? 'Plug the board in first.'
                : 'Pick the board\'s port first.'
          : null,
      banners: [
        if (_error case final e?)
          OmniBanner.error(e, key: const ValueKey('lesson-build-error')),
      ],
      children: (context) => [
        if (!written) ...[
          const OmniSectionHeader('Which port?'),
          if (noBoard) ...[
            const OmniEmptyState(
              key: ValueKey('lesson-no-board'),
              compact: true,
              icon: OmniIcons.board,
              title: 'No board on USB',
              message:
                  'Plug the board in with a cable that carries data, not '
                  'only power, then look again.',
            ),
            OmniButton.ghost(
              key: const ValueKey('lesson-look-again'),
              label: 'Look again',
              icon: OmniIcons.retry,
              onPressed: _look,
            ),
          ],
          for (final p in ports ?? const <String>[])
            OmniListRow(
              key: ValueKey('lesson-port-$p'),
              icon: OmniIcons.board,
              title: p.startsWith('usb:') && ports!.length == 1
                  ? 'The board on USB'
                  : p.split('/').last,
              trailing: p == _port
                  ? Icon(OmniIcons.check, color: OmniPalette.of(context).accent)
                  : null,
              onTap: _step == _Step.writing
                  ? null
                  : () => setState(() => _port = p),
            ),
        ],
        if (_step == _Step.writing)
          OmniBlock.item(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_stage, key: const ValueKey('lesson-flash-stage')),
                const SizedBox(height: OmniGap.text),
                OmniProgressBar(value: _progress, semanticLabel: _stage),
              ],
            ),
          ),
        if (written) ...[
          Text(switch (_kind) {
            'serial' || 'plot' =>
              'The board restarts and runs the lesson. Check on the board '
                  'reads what it prints for a few seconds.',
            _ => prompt ?? 'Look at the board.',
          }, style: OmniText.body),
          if (_kind == 'meter') ...[
            OmniTextField(
              label: 'The meter reads',
              fieldKey: const ValueKey('lesson-reading'),
              controller: _reading,
              kind: OmniFieldKind.number,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              unit: _l.check['measure'] == 'volts' ? 'V' : 'mA',
            ),
          ],
          if (_result case final r?) ...[
            OmniBlock.item(
              child: CheckResultCard(
                result: r,
                key: const ValueKey('lesson-board-result'),
              ),
            ),
          ],
        ],
      ],
    );
  }
}
