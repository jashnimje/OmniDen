/// "Make a project of this", in the workbench's More menu: the circuit on
/// the bench moves into a new project, which opens. A circuit that is a
/// project's already opens that project.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/project_calls.dart';
import '../../state/providers.dart';
import 'project_data.dart';
import 'project_page.dart';

/// The More menu's value for it.
const makeProjectMenu = 'make-project';

/// The menu item.
PopupMenuItem<String> makeProjectMenuItem() => const PopupMenuItem(
  key: ValueKey('workbench-more-project'),
  value: makeProjectMenu,
  child: Text('Make a project of this'),
);

/// Makes circuit [circuit] a project, or finds the project it is in, and
/// opens it over the bench.
Future<void> makeProjectOf(
  BuildContext context,
  WidgetRef ref,
  String circuit,
) async {
  final container = containerOf(ref);
  final list = await container
      .read(engineClientProvider)
      .call(ProjectCalls.list);
  var id = ProjectList(list).projects
      .where((p) => p.circuit == circuit)
      .firstOrNull
      ?.id;
  if (id == null) {
    final r = await callEngineIn(container, ProjectCalls.create, {
      'circuit': circuit,
    });
    if (r['ok'] != true) return;
    id = '${(r['project'] as Map)['id']}';
    container.invalidate(projectListProvider);
  }
  if (!context.mounted) return;
  final project = id;
  unawaited(
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => ProjectPage(id: project))),
  );
}
