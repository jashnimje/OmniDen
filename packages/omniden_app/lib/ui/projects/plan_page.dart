/// A project's plan: what it is for, what it must do (each requirement with
/// its check as a sentence), and the licence Share publishes under.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../api/project_calls.dart';
import '../design/design.dart';
import 'project_actions.dart';
import 'project_data.dart';
import 'requirement_sheet.dart';

/// The licences Share offers, by the engine's id. None is picked until the
/// maker picks one.
const projectLicenceWords = {
  'open_hardware': 'An open hardware licence',
  'share_alike': 'A share-alike licence',
  'public_domain': 'Public domain',
};

/// What a requirement's state reads as.
String requirementStateWords(String state) => switch (state) {
  'passed' => 'Passes in the simulator and on the board',
  'passed_sim' => 'Passes in the simulator',
  'failed' => 'Fails',
  'not_run' => 'Not run yet',
  _ => 'Not checked yet',
};

/// The dot a requirement's state shows.
StatusKind? requirementDot(String state) => switch (state) {
  'passed' || 'passed_sim' => StatusKind.online,
  'failed' => StatusKind.problem,
  _ => null,
};

class PlanPage extends ConsumerWidget {
  const PlanPage({super.key, required this.id});

  final String id;

  Future<void> _goal(BuildContext context, WidgetRef ref, String now) async {
    final container = containerOf(ref);
    final goal = await showPromptSheet(
      context,
      title: 'What it is for',
      label: 'Goal',
      message:
          'One sentence, such as: turn the porch light on when someone '
          'walks up after dark.',
      initial: now,
      allowEmpty: true,
    );
    if (goal == null) return;
    await projectCallIn(container, id, ProjectCalls.update, {'goal': goal});
  }

  Future<void> _licence(
    BuildContext context,
    WidgetRef ref,
    String? now,
  ) async {
    final container = containerOf(ref);
    final picked = await showPickerSheet<String>(
      context,
      title: 'Licence',
      subtitle: 'What others may do with it when you share it',
      selected: now ?? 'none',
      sections: [
        PickerSection([
          for (final MapEntry(:key, :value) in projectLicenceWords.entries)
            PickerItem(key: ValueKey('licence-$key'), value: key, title: value),
          const PickerItem(
            key: ValueKey('licence-none'),
            value: 'none',
            title: 'None chosen',
          ),
        ]),
      ],
    );
    if (picked == null) return;
    await projectCallIn(container, id, ProjectCalls.update, {
      'licence': picked == 'none' ? null : picked,
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(projectProvider(id));
    final p = value.value;
    return ListPage(
      title: 'Plan',
      state: OmniLoad.of(
        value,
        onRetry: () => ref.invalidate(projectProvider(id)),
        error: 'The plan did not load.',
      ),
      actions: [
        OmniIconAction(
          key: const ValueKey('plan-add'),
          icon: OmniIcons.add,
          label: 'Add a requirement',
          onPressed: () =>
              unawaited(showRequirementSheet(context, ref, projectId: id)),
        ),
      ],
      children: (context) {
        if (p == null) return const [];
        return [
          OmniSection(
            title: 'Goal',
            children: [
              OmniListGroup(
                children: [
                  OmniListRow(
                    key: const ValueKey('plan-goal'),
                    icon: Symbols.flag_rounded,
                    title: p.goal.isEmpty ? 'Say what it is for' : p.goal,
                    subtitleLines: 3,
                    chevron: true,
                    divider: false,
                    onTap: () => unawaited(_goal(context, ref, p.goal)),
                  ),
                ],
              ),
            ],
          ),
          OmniSection(
            title: 'What it must do',
            count: '${p.requirements.length}',
            children: [
              if (p.requirements.isEmpty)
                OmniEmptyState(
                  key: const ValueKey('plan-none'),
                  icon: Symbols.checklist_rounded,
                  title: 'No requirements yet',
                  message:
                      'Write each thing it must do. A check makes it a test '
                      'that runs in the simulator and on the board.',
                  compact: true,
                  action: OmniButton.ghost(
                    key: const ValueKey('plan-add-empty'),
                    label: 'Add a requirement',
                    icon: OmniIcons.add,
                    expand: false,
                    onPressed: () => unawaited(
                      showRequirementSheet(context, ref, projectId: id),
                    ),
                  ),
                )
              else
                OmniListGroup(
                  children: [
                    for (final (i, r) in p.requirements.indexed)
                      OmniListRow(
                        key: ValueKey('plan-req-${r.id}'),
                        icon: OmniIcons.test,
                        title: r.text,
                        subtitle: r.words == null
                            ? 'No check yet'
                            : '${r.words}. ${requirementStateWords(r.state)}',
                        subtitleLines: 3,
                        dot: requirementDot(r.state),
                        chevron: true,
                        divider: i < p.requirements.length - 1,
                        onTap: () => unawaited(
                          showRequirementSheet(
                            context,
                            ref,
                            projectId: id,
                            requirement: r,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          OmniSection(
            title: 'Sharing',
            children: [
              OmniListGroup(
                children: [
                  OmniListRow(
                    key: const ValueKey('plan-licence'),
                    icon: Symbols.license_rounded,
                    title: 'Licence',
                    value: p.licence == null
                        ? 'None chosen'
                        : projectLicenceWords[p.licence] ?? p.licence,
                    chevron: true,
                    divider: false,
                    onTap: () => unawaited(_licence(context, ref, p.licence)),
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
