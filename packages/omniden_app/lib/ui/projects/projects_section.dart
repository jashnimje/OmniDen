/// Projects on Make: the project touched last with its next step, the
/// others, New project and My parts, in front of everything else. And the
/// page with every project.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../design/design.dart';
import 'my_parts_page.dart';
import 'new_project_page.dart';
import 'project_actions.dart';
import 'project_data.dart';

/// How many projects Make shows before All projects.
const makeProjectRows = 3;

Future<void> _push(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

/// The project touched last as one card: its name, stage and next step,
/// with Continue.
class ProjectContinueCard extends StatelessWidget {
  const ProjectContinueCard({super.key, required this.project});

  final ProjectSummary project;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    return OmniCard(
      key: const ValueKey('project-continue-card'),
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Carry on · ${project.stageTitle}',
            style: OmniText.label.copyWith(color: palette.muted),
          ),
          const SizedBox(height: OmniSpace.xs),
          Text(project.name, style: OmniText.section),
          const SizedBox(height: OmniSpace.xs),
          Text(project.next, style: OmniText.captionOf(context)),
          const SizedBox(height: OmniSpace.md),
          OmniButton(
            key: const ValueKey('project-continue'),
            label: 'Continue',
            icon: OmniIcons.play,
            onPressed: () => unawaited(openProject(context, project.id)),
          ),
        ],
      ),
    );
  }
}

/// One project as a row: its stage and next step.
Widget projectRow(
  BuildContext context,
  ProjectSummary p, {
  bool divider = true,
}) => OmniListRow(
  key: ValueKey('project-${p.id}'),
  icon: Symbols.folder_rounded,
  title: p.name,
  subtitle: '${p.stageTitle} · ${p.next}',
  subtitleLines: 2,
  dot: p.trusted ? null : StatusKind.warning,
  chevron: true,
  divider: divider,
  onTap: () => unawaited(openProject(context, p.id)),
);

/// Make's first section.
class MakeProjectsSection extends ConsumerWidget {
  const MakeProjectsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(projectListProvider).value;
    final all = list?.projects ?? const <ProjectSummary>[];
    final last = list?.lastProject;
    final others = all.where((p) => p.id != last?.id).take(makeProjectRows);
    return OmniSection(
      key: const ValueKey('make-projects'),
      title: 'Projects',
      count: all.isEmpty ? null : '${all.length}',
      children: [
        if (last != null) ProjectContinueCard(project: last),
        OmniListGroup(
          children: [
            for (final p in others) projectRow(context, p),
            if (all.length > makeProjectRows + 1)
              OmniListRow(
                key: const ValueKey('make-projects-all'),
                icon: Symbols.folder_open_rounded,
                title: 'All projects',
                chevron: true,
                onTap: () => unawaited(_push(context, const ProjectsPage())),
              ),
            OmniListRow(
              key: const ValueKey('make-project-new'),
              icon: OmniIcons.add,
              title: 'New project',
              subtitle: all.isEmpty
                  ? 'Plan it, wire it, code it, prove it and add it to the home'
                  : 'Blank, or from a lesson, a sample or a file',
              chevron: true,
              onTap: () => unawaited(_push(context, const NewProjectPage())),
            ),
            OmniListRow(
              key: const ValueKey('make-my-parts'),
              icon: Symbols.inventory_2_rounded,
              title: myPartsTitle,
              subtitle: 'The parts on your desk, with counts and prices',
              chevron: true,
              divider: false,
              onTap: () => unawaited(_push(context, const MyPartsPage())),
            ),
          ],
        ),
      ],
    );
  }
}

/// Every project, the one touched last first.
class ProjectsPage extends ConsumerWidget {
  const ProjectsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(projectListProvider);
    final all = value.value?.projects ?? const <ProjectSummary>[];
    return ListPage(
      title: 'Projects',
      state: OmniLoad.of(
        value,
        isEmpty: (l) => l.projects.isEmpty,
        onRetry: () => ref.invalidate(projectListProvider),
        error: 'The projects did not load.',
      ),
      actions: [
        OmniIconAction(
          key: const ValueKey('projects-new'),
          icon: OmniIcons.add,
          label: 'New project',
          onPressed: () => unawaited(_push(context, const NewProjectPage())),
        ),
      ],
      empty: OmniEmptyState(
        key: const ValueKey('projects-none'),
        icon: Symbols.folder_rounded,
        title: 'No projects yet',
        message: 'A project holds a build from the plan to the finished board.',
        action: OmniButton(
          key: const ValueKey('projects-new-empty'),
          label: 'New project',
          icon: OmniIcons.add,
          expand: false,
          onPressed: () => unawaited(_push(context, const NewProjectPage())),
        ),
      ),
      children: (context) => [
        OmniListGroup(
          children: [
            for (final (i, p) in all.indexed)
              projectRow(context, p, divider: i < all.length - 1),
          ],
        ),
      ],
    );
  }
}
