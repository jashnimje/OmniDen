/// A project's checklist, by stage. A new project starts with the tasks of
/// its stages, some ticked by themselves at a milestone (the checks pass, a
/// flash), and the maker adds their own.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/project_calls.dart';
import '../design/design.dart';
import 'project_actions.dart';
import 'project_data.dart';

class TasksPage extends ConsumerWidget {
  const TasksPage({super.key, required this.id});

  final String id;

  Future<void> _add(BuildContext context, WidgetRef ref, ProjectView p) async {
    final container = containerOf(ref);
    final text = await showPromptSheet(
      context,
      title: 'New task',
      label: 'What to do',
      action: 'Add',
    );
    if (text == null || text.isEmpty || !context.mounted) return;
    final stage = await showPickerSheet<String>(
      context,
      title: 'At which stage',
      selected: p.stage,
      sections: [
        PickerSection([
          for (final s in p.stages)
            PickerItem(
              key: ValueKey('task-stage-${s.id}'),
              value: s.id,
              title: s.title,
            ),
        ]),
      ],
    );
    if (stage == null) return;
    await projectCallIn(container, id, ProjectCalls.taskAdd, {
      'text': text,
      'stage': stage,
    });
  }

  Future<void> _more(
    BuildContext context,
    WidgetRef ref,
    TaskView t,
    String choice,
  ) async {
    final container = containerOf(ref);
    if (choice == 'rename') {
      final text = await showPromptSheet(
        context,
        title: 'Change the task',
        label: 'What to do',
        initial: t.text,
      );
      if (text == null || text.isEmpty) return;
      await projectCallIn(
        container,
        id,
        ProjectCalls.taskSet,
        ProjectCalls.taskArgs(id, t.id, text: text),
      );
      return;
    }
    final yes = await confirm(
      context,
      title: 'Remove this task?',
      body: t.text,
      action: 'Remove',
      destructive: true,
    );
    if (yes) {
      await projectCallIn(container, id, ProjectCalls.taskRemove, {
        'task': t.id,
      });
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(projectProvider(id));
    final p = value.value;
    return ListPage(
      title: 'Tasks',
      state: OmniLoad.of(
        value,
        onRetry: () => ref.invalidate(projectProvider(id)),
        error: 'The tasks did not load.',
      ),
      actions: [
        if (p != null)
          OmniIconAction(
            key: const ValueKey('tasks-add'),
            icon: OmniIcons.add,
            label: 'Add a task',
            onPressed: () => unawaited(_add(context, ref, p)),
          ),
      ],
      children: (context) => [
        if (p != null)
          for (final s in p.stages)
            if (p.tasks.any((t) => t.stage == s.id))
              OmniSection(
                key: ValueKey('tasks-stage-${s.id}'),
                title: s.title,
                count: '${s.done} of ${s.of}',
                children: [
                  OmniListGroup(
                    children: [
                      for (final t in p.tasks.where((t) => t.stage == s.id))
                        OmniListRow(
                          key: ValueKey('task-${t.id}'),
                          leading: Checkbox(
                            key: ValueKey('task-check-${t.id}'),
                            value: t.done,
                            onChanged: (v) => unawaited(
                              projectCall(
                                ref,
                                id,
                                ProjectCalls.taskSet,
                                ProjectCalls.taskArgs(id, t.id, done: v),
                              ),
                            ),
                          ),
                          title: t.text,
                          subtitle: t.byItself
                              ? 'Ticks itself when it happens'
                              : null,
                          trailing: PopupMenuButton<String>(
                            key: ValueKey('task-more-${t.id}'),
                            tooltip: 'More for ${t.text}',
                            icon: const Icon(OmniIcons.more),
                            onSelected: (v) =>
                                unawaited(_more(context, ref, t, v)),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                key: ValueKey('task-rename'),
                                value: 'rename',
                                child: Text('Change the words'),
                              ),
                              PopupMenuItem(
                                key: ValueKey('task-remove'),
                                value: 'remove',
                                child: Text('Remove'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
      ],
    );
  }
}
