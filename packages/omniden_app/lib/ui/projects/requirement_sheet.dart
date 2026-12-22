/// A requirement and its check, in one sheet: the words, then the check in
/// the lesson check format, one kind at a time. The engine checks the
/// result when it is saved, and the page shows it back as a sentence.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/project_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import 'project_actions.dart';
import 'project_data.dart';

/// The check kinds a requirement can use, as the lessons name them.
const checkKindWords = {
  'none': 'No check yet',
  'serial': 'It prints lines on serial',
  'plot': 'A value it prints stays in a range',
  'pin': 'A pin is high or low',
  'meter': 'The meter reads a voltage',
  'web': 'Its web page answers',
  'mqtt': 'It publishes on MQTT',
  'display': 'Its display shows text',
  'manual': 'I check it by eye and tick it',
};

/// Opens the sheet for a new requirement, or for [requirement].
Future<void> showRequirementSheet(
  BuildContext context,
  WidgetRef ref, {
  required String projectId,
  RequirementView? requirement,
}) => SheetTemplate.show<void>(
  context,
  builder: (_) =>
      _RequirementSheet(projectId: projectId, requirement: requirement),
);

class _RequirementSheet extends ConsumerStatefulWidget {
  const _RequirementSheet({required this.projectId, this.requirement});

  final String projectId;
  final RequirementView? requirement;

  @override
  ConsumerState<_RequirementSheet> createState() => _RequirementSheetState();
}

class _RequirementSheetState extends ConsumerState<_RequirementSheet> {
  late final Json _old = widget.requirement?.check ?? const {};
  late String _kind = '${_old['kind'] ?? 'none'}';
  late final _text = TextEditingController(text: widget.requirement?.text);
  late final _a = TextEditingController(text: _first());
  late final _b = TextEditingController(text: _second());
  late final _min = TextEditingController(text: _num(_old['min']));
  late final _max = TextEditingController(text: _num(_old['max']));
  late final _prompt = TextEditingController(text: _old['prompt'] as String?);
  late final _runMs = TextEditingController(text: _num(_old['run_ms']));
  late bool _high = (_expect()?['level'] ?? 'high') == 'high';

  static String? _num(Object? v) => v == null ? null : '$v';

  Json? _expect() => switch (_old['expect']) {
    final List l when l.isNotEmpty => (l.first as Map).cast(),
    _ => null,
  };

  /// The first field of the kind: the lines, the value, the pin, the
  /// probes, the address, the topic or the display.
  String? _first() => switch (_old['kind']) {
    'serial' => (_old['lines'] as List?)?.join('\n'),
    'plot' => _old['value'] as String?,
    'pin' => _expect()?['pin'] as String?,
    'meter' => (_old['between'] as List?)?.join(', '),
    'web' => _old['url'] as String?,
    'mqtt' => _old['topic'] as String?,
    'display' => _old['part'] as String?,
    _ => null,
  };

  /// The second field: the time of a pin check, or the text a page,
  /// message or display holds.
  String? _second() => switch (_old['kind']) {
    'pin' => _num(_expect()?['at_ms']),
    'web' || 'mqtt' || 'display' => (_old['contains'] as List?)?.join('\n'),
    _ => null,
  };

  @override
  void dispose() {
    for (final c in [_text, _a, _b, _min, _max, _prompt, _runMs]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> _lines(TextEditingController c) => [
    for (final l in c.text.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];

  num? _number(TextEditingController c) => num.tryParse(c.text.trim());

  /// The check the fields make, in the lesson format, or null for none.
  /// Whether it is right is the engine's to say when it is saved.
  Json? _check() {
    if (_kind == 'none') return null;
    final runMs = int.tryParse(_runMs.text.trim());
    final prompt = _prompt.text.trim().isEmpty ? null : _prompt.text.trim();
    return {
      'kind': _kind,
      'run_ms': ?runMs,
      ...switch (_kind) {
        'serial' => {'lines': _lines(_a)},
        'plot' => {
          'value': _a.text.trim(),
          'min': ?_number(_min),
          'max': ?_number(_max),
        },
        'pin' => {
          'expect': [
            {
              'pin': _a.text.trim(),
              'at_ms': ?int.tryParse(_b.text.trim()),
              'level': _high ? 'high' : 'low',
            },
          ],
        },
        'meter' => {
          'measure': 'volts',
          'between': [
            for (final p in _a.text.split(','))
              if (p.trim().isNotEmpty) p.trim(),
          ],
          'min': ?_number(_min),
          'max': ?_number(_max),
        },
        'web' => {'url': _a.text.trim(), 'contains': _lines(_b)},
        'mqtt' => {'topic': _a.text.trim(), 'contains': _lines(_b)},
        'display' => {'part': _a.text.trim(), 'contains': _lines(_b)},
        _ => const <String, Object?>{},
      },
      'prompt': ?prompt,
    };
  }

  Future<void> _pickKind() async {
    final kind = await showPickerSheet<String>(
      context,
      title: 'How it is checked',
      selected: _kind,
      sections: [
        PickerSection([
          for (final MapEntry(:key, :value) in checkKindWords.entries)
            PickerItem(
              key: ValueKey('check-kind-$key'),
              value: key,
              title: value,
            ),
        ]),
      ],
    );
    if (kind != null && mounted) setState(() => _kind = kind);
  }

  Future<void> _save() async {
    final r = widget.requirement;
    final args = {
      'text': _text.text.trim(),
      'check': _check(),
      if (r != null) 'req': r.id,
    };
    final reply = await projectCall(
      ref,
      widget.projectId,
      r == null ? ProjectCalls.requireAdd : ProjectCalls.requireSet,
      args,
    );
    if (reply['ok'] == true && mounted) Navigator.of(context).pop();
  }

  Future<void> _remove() async {
    final r = widget.requirement!;
    final yes = await confirm(
      context,
      title: 'Remove this requirement?',
      body: 'Its check and its test results go with it.',
      action: 'Remove',
      destructive: true,
    );
    if (!yes || !mounted) return;
    final reply = await projectCall(
      ref,
      widget.projectId,
      ProjectCalls.requireRemove,
      {'req': r.id},
    );
    if (reply['ok'] == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final (first, second) = switch (_kind) {
      'serial' => ('The lines it prints, one a line', null),
      'plot' => ('The value\'s name, such as volts', null),
      'pin' => ('The board pin, such as D5', 'At this time, in ms'),
      'meter' => ('The two pins the probes touch, red first', null),
      'web' => ('The address, such as /', 'Text the page holds, one a line'),
      'mqtt' => ('The topic', 'What it publishes, one a line'),
      'display' => ('The display part, such as lcd1', 'The text it shows'),
      _ => (null, null),
    };
    return SheetTemplate(
      title: widget.requirement == null ? 'New requirement' : 'Requirement',
      primaryLabel: 'Save',
      primaryKey: const ValueKey('req-save'),
      onPrimary: _text.text.trim().isEmpty ? null : () => unawaited(_save()),
      missing: 'Say what it must do first.',
      secondaryLabel: widget.requirement == null ? null : 'Remove',
      onSecondary: widget.requirement == null
          ? null
          : () => unawaited(_remove()),
      children: (context) => [
        OmniTextField(
          label: 'What it must do',
          fieldKey: const ValueKey('req-text'),
          controller: _text,
          hint: 'The light comes on within one second of motion',
          onChanged: (_) => setState(() {}),
        ),
        OmniFormRow(
          key: const ValueKey('req-kind'),
          label: 'How it is checked',
          value: checkKindWords[_kind] ?? _kind,
          onTap: () => unawaited(_pickKind()),
        ),
        if (first != null)
          OmniTextField(
            label: first,
            fieldKey: const ValueKey('req-first'),
            controller: _a,
            kind: _kind == 'serial'
                ? OmniFieldKind.multiline
                : OmniFieldKind.text,
          ),
        if (second != null)
          OmniTextField(
            label: second,
            fieldKey: const ValueKey('req-second'),
            controller: _b,
            kind: _kind == 'pin'
                ? OmniFieldKind.number
                : OmniFieldKind.multiline,
          ),
        if (_kind == 'pin')
          OmniSegmented<bool>(
            key: const ValueKey('req-level'),
            segments: const [
              OmniSegment(true, 'High', key: ValueKey('req-level-high')),
              OmniSegment(false, 'Low', key: ValueKey('req-level-low')),
            ],
            selected: _high,
            onChanged: (v) => setState(() => _high = v),
          ),
        if (_kind == 'plot' || _kind == 'meter') ...[
          OmniTextField(
            label: 'At least',
            fieldKey: const ValueKey('req-min'),
            controller: _min,
            kind: OmniFieldKind.number,
            unit: _kind == 'meter' ? 'V' : null,
          ),
          OmniTextField(
            label: 'At most',
            fieldKey: const ValueKey('req-max'),
            controller: _max,
            kind: OmniFieldKind.number,
            unit: _kind == 'meter' ? 'V' : null,
          ),
        ],
        if (_kind != 'none') ...[
          OmniTextField(
            label: _kind == 'manual'
                ? 'What to look for'
                : 'What to look for on the real board',
            fieldKey: const ValueKey('req-prompt'),
            controller: _prompt,
          ),
          OmniTextField(
            label: 'How long it runs',
            fieldKey: const ValueKey('req-run'),
            controller: _runMs,
            kind: OmniFieldKind.number,
            unit: 'ms',
            hint: '3000',
          ),
        ],
      ],
    );
  }
}

/// [r]'s last runs in words: `In the simulator: passed. On the board: not
/// run yet`.
String testRunsWords(RequirementView r) {
  String one(Json? run) => switch (run?['passed']) {
    true => 'passed',
    false => 'failed',
    _ when run != null => 'waiting on you',
    _ => 'not run yet',
  };
  return 'In the simulator: ${one(r.sim)}. On the board: ${one(r.board)}';
}

/// Why [run] did not pass, from the engine, or null.
String? whyNot(Json? run) =>
    run == null || run['passed'] == true ? null : run['why'] as String?;
