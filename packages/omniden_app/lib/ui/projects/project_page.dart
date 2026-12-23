/// One project: its stages in a step bar under the title, the next step as
/// one card in front, then a row for each part of it, each opening its own
/// page.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_sim/omniden_sim.dart' show boardById;

import '../../api/project_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import '../workbench/workbench_page.dart';
import 'code_page.dart';
import 'log_page.dart';
import 'plan_page.dart';
import 'project_actions.dart';
import 'project_data.dart';
import 'project_home_page.dart';
import 'project_parts_page.dart';
import 'tasks_page.dart';
import 'tests_page.dart';

/// Where each stage of the step bar opens, by its id.
enum ProjectPart { plan, parts, circuit, code, tests, tasks, log, home }

/// The part of the project a stage is about.
ProjectPart partForStage(String stage) => switch (stage) {
  'plan' => ProjectPart.plan,
  'breadboard' || 'final' => ProjectPart.circuit,
  'code' => ProjectPart.code,
  'simulate' || 'board' => ProjectPart.tests,
  'done' => ProjectPart.home,
  _ => ProjectPart.tasks,
};

/// Opens [part] of project [id], and reads the project again after, since
/// the workbench can change its parts and its code.
Future<void> openProjectPart(
  BuildContext context,
  WidgetRef ref,
  String id,
  ProjectPart part, {
  String? circuit,
}) async {
  final container = containerOf(ref);
  if (part == ProjectPart.circuit) {
    if (circuit == null) return;
    await ToolPage.open<void>(context, (_) => WorkbenchPage(id: circuit));
    refreshProjectIn(container, id);
    return;
  }
  final page = switch (part) {
    ProjectPart.plan => PlanPage(id: id),
    ProjectPart.parts => ProjectPartsPage(id: id),
    ProjectPart.code => CodePage(id: id),
    ProjectPart.tests => TestsPage(id: id),
    ProjectPart.tasks => TasksPage(id: id),
    ProjectPart.log => LogPage(id: id),
    _ => ProjectHomePage(id: id),
  };
  await Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => page));
}

class ProjectPage extends ConsumerWidget {
  const ProjectPage({super.key, required this.id});

  final String id;

  Future<void> _rename(BuildContext context, WidgetRef ref, String now) async {
    final container = containerOf(ref);
    final name = await showPromptSheet(
      context,
      title: 'Rename the project',
      label: 'Name',
      initial: now,
    );
    if (name == null || name.isEmpty) return;
    await projectCallIn(container, id, ProjectCalls.update, {'name': name});
  }

  /// Shares the project as a zip. The first share asks once which licence
  /// it goes out under, when the Plan page has none, and keeps the answer.
  /// Backing out of that question shares nothing.
  Future<void> _export(
    BuildContext context,
    WidgetRef ref,
    ProjectView p,
  ) async {
    final container = containerOf(ref);
    if (p.licence == null && !p.licenceAsked) {
      final picked = await showPickerSheet<String>(
        context,
        title: 'Share it under a licence?',
        subtitle:
            'What others may do with it. Asked once, and changed on the Plan '
            'page.',
        sections: [
          PickerSection([
            for (final MapEntry(:key, :value) in projectLicenceWords.entries)
              PickerItem(
                key: ValueKey('share-licence-$key'),
                value: key,
                title: value,
              ),
            const PickerItem(
              key: ValueKey('share-licence-none'),
              value: 'none',
              title: 'No licence for now',
            ),
          ]),
        ],
      );
      if (picked == null) return;
      final set = await projectCallIn(container, id, ProjectCalls.update, {
        'licence': picked == 'none' ? null : picked,
      });
      if (set['ok'] != true) return;
    }
    final r = await callClient(
      container.read(engineClientProvider),
      ProjectCalls.export,
      {'id': id},
    );
    if (r['ok'] != true) return;
    await container.read(projectShareProvider)(
      base64Decode('${r['data']}'),
      '${r['name']}',
      'application/zip',
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, String name) async {
    final container = containerOf(ref);
    final yes = await confirm(
      context,
      title: 'Delete $name?',
      body:
          'Its plan, code versions, tasks, build log and photos are deleted. '
          'Its circuit stays in the workbench.',
      action: 'Delete',
      destructive: true,
    );
    if (!yes) return;
    final r = await callClient(
      container.read(engineClientProvider),
      ProjectCalls.remove,
      {'id': id},
    );
    container.invalidate(projectListProvider);
    if (r['ok'] == true && context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(projectProvider(id));
    final p = value.value;
    return DetailPage(
      title: p?.name ?? 'Project',
      state: OmniLoad.of(
        value,
        onRetry: () => ref.invalidate(projectProvider(id)),
        error: 'The project did not load.',
      ),
      actions: [
        if (p != null)
          PopupMenuButton<String>(
            key: const ValueKey('project-more'),
            tooltip: 'More',
            icon: const Icon(OmniIcons.more),
            onSelected: (v) => unawaited(switch (v) {
              'rename' => _rename(context, ref, p.name),
              'export' => _export(context, ref, p),
              _ => _remove(context, ref, p.name),
            }),
            itemBuilder: (_) => const [
              PopupMenuItem(
                key: ValueKey('project-more-rename'),
                value: 'rename',
                child: Text('Rename'),
              ),
              PopupMenuItem(
                key: ValueKey('project-more-export'),
                value: 'export',
                child: Text('Share as a zip'),
              ),
              PopupMenuItem(
                key: ValueKey('project-more-delete'),
                value: 'delete',
                child: Text('Delete'),
              ),
            ],
          ),
      ],
      banners: [
        if (p != null && !p.trusted)
          OmniBanner.warning(
            'This project came from a file or an agent. Its checks do not '
            'run and its code is not flashed until you trust it.',
            key: const ValueKey('project-untrusted'),
            actionLabel: 'Trust it',
            onAction: () => unawaited(projectCall(ref, id, ProjectCalls.trust)),
          ),
      ],
      hero: p == null ? null : _NextCard(project: p),
      tabs: p == null ? null : _StageBar(project: p),
      children: (context) => [
        if (p != null) ...[
          if (p.goal.isNotEmpty)
            OmniCard(
              title: 'The goal',
              child: Text(
                p.goal,
                key: const ValueKey('project-goal'),
                style: OmniText.body,
              ),
            ),
          OmniListGroup(
            key: const ValueKey('project-parts-rows'),
            children: _rows(context, ref, p),
          ),
        ],
      ],
    );
  }

  List<Widget> _rows(BuildContext context, WidgetRef ref, ProjectView p) {
    final tests = p.tests;
    final done = p.tasks.where((t) => t.done).length;
    final board = p.boards.firstOrNull;
    OmniListRow row(
      ProjectPart part,
      IconData icon,
      String title,
      String subtitle,
    ) => OmniListRow(
      key: ValueKey('project-row-${part.name}'),
      icon: icon,
      title: title,
      subtitle: subtitle,
      chevron: true,
      divider: part != ProjectPart.home,
      onTap: () => unawaited(
        openProjectPart(context, ref, id, part, circuit: p.circuit),
      ),
    );

    return [
      row(
        ProjectPart.plan,
        Symbols.flag_rounded,
        'Plan',
        p.requirements.isEmpty
            ? 'The goal and what it must do'
            : '${p.requirements.length} requirements',
      ),
      row(
        ProjectPart.parts,
        Symbols.inventory_2_rounded,
        'Parts',
        'What is on hand, what to buy and what it costs',
      ),
      row(
        ProjectPart.circuit,
        Symbols.construction_rounded,
        'Circuit',
        [
          if (board != null) boardById(board)?.name ?? board,
          'open it on the workbench',
        ].join(' · '),
      ),
      row(
        ProjectPart.code,
        Symbols.code_rounded,
        'Code',
        p.versions == 0
            ? 'No version saved yet'
            : p.versions == 1
            ? '1 version'
            : '${p.versions} versions',
      ),
      row(
        ProjectPart.tests,
        OmniIcons.test,
        'Tests',
        '${tests['simPassed'] ?? 0} of ${tests['checked'] ?? 0} pass in the '
            'simulator',
      ),
      row(
        ProjectPart.tasks,
        Symbols.checklist_rounded,
        'Tasks',
        '$done of ${p.tasks.length} done',
      ),
      row(
        ProjectPart.log,
        Symbols.photo_library_rounded,
        'Build log',
        p.log.length == 1 ? '1 entry' : '${p.log.length} entries',
      ),
      row(
        ProjectPart.home,
        OmniIcons.home,
        'In your home',
        p.homeDevice == null
            ? 'Add the finished board to the home'
            : 'Joined the home',
      ),
    ];
  }
}

/// The next step as one card, with the button that goes there.
class _NextCard extends ConsumerWidget {
  const _NextCard({required this.project});

  final ProjectView project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = project.next;
    final stage = '${next['stage'] ?? project.stage}';
    final title = project.stages
        .where((s) => s.id == stage)
        .map((s) => s.title)
        .firstOrNull;
    return OmniHeroCard(
      key: const ValueKey('project-next'),
      title: '${next['text'] ?? ''}',
      subtitle: title == null ? null : 'Stage: $title',
      tone: HeroTone.plain,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: OmniButton(
          key: const ValueKey('project-next-go'),
          label: 'Go there',
          icon: OmniIcons.chevron,
          expand: false,
          onPressed: () => unawaited(
            openProjectPart(
              context,
              ref,
              project.id,
              next['requirement'] != null
                  ? ProjectPart.tests
                  : partForStage(stage),
              circuit: project.circuit,
            ),
          ),
        ),
      ),
    );
  }
}

/// The stages, Plan to Done, as a row of chips. A stage never locks the
/// next, so each opens its part of the project.
class _StageBar extends ConsumerWidget {
  const _StageBar({required this.project});

  final ProjectView project;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SingleChildScrollView(
    key: const ValueKey('project-stages'),
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final s in project.stages)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: OmniSpace.sm),
            child: OmniFilterChip(
              key: ValueKey('project-stage-${s.id}'),
              label: s.title,
              selected: s.id == project.stage,
              icon: s.complete ? OmniIcons.check : null,
              onTap: () => unawaited(
                openProjectPart(
                  context,
                  ref,
                  project.id,
                  partForStage(s.id),
                  circuit: project.circuit,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
