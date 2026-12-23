/// In your home: how the finished board joins the home on the Omni Den
/// firmware, each part the circuit has on the pin it uses, and the board in
/// the home it became.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/project_calls.dart';
import '../../api/suggestion_calls.dart';
import '../../state/providers.dart';
import '../automations/rule_editor.dart';
import '../design/design.dart';
import '../make/make_screen.dart' show boardsIn;
import 'project_actions.dart';
import 'project_data.dart';

class ProjectHomePage extends ConsumerWidget {
  const ProjectHomePage({super.key, required this.id});

  final String id;

  Future<String?> _pickBoard(BuildContext context, WidgetRef ref) async {
    final boards = boardsIn(ref.read(devicesProvider).value ?? const []);
    return showPickerSheet<String>(
      context,
      title: 'Which board is it',
      subtitle: 'A board in the home running Omni Den',
      sections: [
        PickerSection([
          for (final b in boards)
            PickerItem(
              key: ValueKey('home-board-${b.id}'),
              value: b.id,
              title: b.name,
              icon: OmniIcons.board,
            ),
        ]),
      ],
    );
  }

  Future<void> _apply(BuildContext context, WidgetRef ref) async {
    final container = containerOf(ref);
    final device = await _pickBoard(context, ref);
    if (device == null || !context.mounted) return;
    final yes = await confirm(
      context,
      title: 'Set the board up?',
      body:
          'Its pins are set for the parts in the circuit, beside the pins it '
          'has already.',
      action: 'Set it up',
    );
    if (!yes) return;
    await projectCallIn(container, id, ProjectCalls.homeApply, {
      'device': device,
    });
  }

  Future<void> _link(BuildContext context, WidgetRef ref) async {
    final container = containerOf(ref);
    final device = await _pickBoard(context, ref);
    if (device == null) return;
    await projectCallIn(container, id, ProjectCalls.homeLink, {
      'device': device,
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(projectHomeProvider(id));
    final plan = value.value;
    final pins = [
      for (final p in plan?['pins'] as List? ?? const [])
        (p as Map).cast<String, Object?>(),
    ];
    final periph = [
      for (final p in plan?['peripherals'] as List? ?? const [])
        (p as Map).cast<String, Object?>(),
    ];
    final left = [
      for (final p in plan?['left'] as List? ?? const [])
        (p as Map).cast<String, Object?>(),
    ];
    final offered = [
      for (final s in plan?['suggestions'] as List? ?? const [])
        Suggestion.fromJson((s as Map).cast<String, Object?>()),
    ];
    return ListPage(
      title: 'In your home',
      state: OmniLoad.of(
        value,
        onRetry: () => ref.invalidate(projectHomeProvider(id)),
        error: 'The plan did not load.',
      ),
      banners: [
        if (plan != null && plan['firmware'] != true)
          const OmniBanner.warning(
            'The Omni Den firmware does not run on this board yet.',
          ),
        if (plan?['device'] case final String device)
          OmniBanner.info(
            'This project is $device in your home.',
            key: const ValueKey('home-linked'),
          ),
      ],
      bottom: OmniActionBar(
        secondary: OmniButton.ghost(
          key: const ValueKey('home-link'),
          label: 'It is already set up',
          onPressed: () => unawaited(_link(context, ref)),
        ),
        primary: OmniButton(
          key: const ValueKey('home-apply'),
          label: 'Set up the board',
          icon: OmniIcons.board,
          onPressed: pins.isEmpty
              ? null
              : () => unawaited(_apply(context, ref)),
        ),
        missing: pins.isEmpty
            ? 'The circuit has no part the firmware sets up on a pin.'
            : null,
      ),
      children: (context) => [
        Text(
          'Put Omni Den on the board, then set it up here: every part below '
          'joins the home on the pin the circuit uses, with no code.',
          style: OmniText.body,
        ),
        OmniSection(
          title: 'Set up on its pins',
          count: '${pins.length}',
          children: [
            OmniListGroup(
              children: [
                for (final (i, p) in pins.indexed)
                  OmniListRow(
                    key: ValueKey('home-pin-${p['part']}'),
                    icon: OmniIcons.board,
                    title: '${p['label'] ?? p['name']}',
                    subtitle: '${p['words']}, named ${p['name']} on the board',
                    divider: i < pins.length - 1,
                  ),
              ],
            ),
          ],
        ),
        if (periph.isNotEmpty)
          OmniSection(
            title: 'Set up on the board\'s page',
            children: [
              OmniListGroup(
                children: [
                  for (final (i, p) in periph.indexed)
                    OmniListRow(
                      key: ValueKey('home-periph-${p['part']}'),
                      icon: OmniIcons.sensor,
                      title: '${p['part']}',
                      subtitle: [
                        '${p['type']}',
                        if (p['pin'] case final String pin) 'on pin $pin',
                      ].join(' '),
                      divider: i < periph.length - 1,
                    ),
                ],
              ),
            ],
          ),
        if (offered.isNotEmpty)
          OmniSection(
            key: const ValueKey('home-suggestions'),
            title: 'Make it automatic',
            count: '${offered.length}',
            children: [
              for (final s in offered)
                _OfferedRule(
                  key: ValueKey('home-suggestion-${s.id}'),
                  projectId: id,
                  suggestion: s,
                ),
            ],
          ),
        if (left.isNotEmpty)
          OmniSection(
            title: 'Not set up',
            children: [
              OmniListGroup(
                children: [
                  for (final (i, p) in left.indexed)
                    OmniListRow(
                      key: ValueKey('home-left-${p['part']}'),
                      icon: OmniIcons.info,
                      title: '${p['part']}',
                      subtitle: '${p['why']}',
                      divider: i < left.length - 1,
                    ),
                ],
              ),
            ],
          ),
      ],
    );
  }
}

/// One behaviour requirement offered as an automation for the board, in
/// the engine's words, with Make it (the rule editor, opened on the rule
/// to check and save) and Not now, as Home offers a habit.
class _OfferedRule extends ConsumerWidget {
  const _OfferedRule({
    super.key,
    required this.projectId,
    required this.suggestion,
  });

  final String projectId;
  final Suggestion suggestion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = suggestion;
    return OmniCard(
      child: OmniFlow(
        children: [
          Text(s.words, style: OmniText.body),
          if (s.sentence.isNotEmpty) AutomationSentence(s.sentence),
          Wrap(
            spacing: OmniSpace.sm,
            runSpacing: OmniSpace.sm,
            children: [
              OmniButton(
                key: ValueKey('home-suggestion-make-${s.id}'),
                label: 'Make it',
                icon: OmniIcons.add,
                expand: false,
                onPressed: () async {
                  final container = containerOf(ref);
                  await openRuleEditor(context, spec: s.spec);
                  refreshProjectIn(container, projectId);
                },
              ),
              OmniButton.ghost(
                key: ValueKey('home-suggestion-not-now-${s.id}'),
                label: 'Not now',
                expand: false,
                onPressed: () async {
                  final container = containerOf(ref);
                  await SuggestionCalls.notNow(
                    container.read(engineClientProvider),
                    s.id,
                  );
                  refreshProjectIn(container, projectId);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
