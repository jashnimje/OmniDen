/// A project's code: numbered versions that are never written over, with
/// the one that passed the checks and the one on the real board marked.
/// Save a version keeps the bench's code as the next number.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../api/project_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import '../learn/code_view.dart';
import 'project_actions.dart';
import 'project_data.dart';

/// Why a version was saved, in words.
String versionReasonWords(String reason) => switch (reason) {
  'start' => 'Where it started',
  'flash' => 'Saved before a flash',
  'import' => 'From a file',
  'passed' => 'Kept when it first passed a check',
  _ => 'Saved',
};

class CodePage extends ConsumerWidget {
  const CodePage({super.key, required this.id});

  final String id;

  Future<void> _save(BuildContext context, WidgetRef ref) async {
    final container = containerOf(ref);
    final label = await showPromptSheet(
      context,
      title: 'Save a version',
      label: 'What changed',
      message:
          'The code on the bench is kept as the next version. No '
          'version is ever written over.',
      action: 'Save',
      allowEmpty: true,
    );
    if (label == null) return;
    await projectCallIn(container, id, ProjectCalls.codeSave, {
      if (label.isNotEmpty) 'label': label,
    });
    container.invalidate(projectCodeProvider((id: id, version: null)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(projectCodeProvider((id: id, version: null)));
    final versions = value.value?.versions ?? const <Json>[];
    return ListPage(
      title: 'Code',
      state: OmniLoad.of(
        value,
        isEmpty: (c) => c.versions.isEmpty,
        onRetry: () =>
            ref.invalidate(projectCodeProvider((id: id, version: null))),
        error: 'The code versions did not load.',
      ),
      actions: [
        OmniIconAction(
          key: const ValueKey('code-save'),
          icon: Symbols.save_rounded,
          label: 'Save a version',
          onPressed: () => unawaited(_save(context, ref)),
        ),
      ],
      empty: OmniEmptyState(
        key: const ValueKey('code-none'),
        icon: Symbols.code_rounded,
        title: 'No code saved yet',
        message: 'Write the code on the bench, then save it here as version 1.',
        action: OmniButton(
          key: const ValueKey('code-save-empty'),
          label: 'Save a version',
          expand: false,
          onPressed: () => unawaited(_save(context, ref)),
        ),
      ),
      children: (context) => [
        OmniListGroup(
          children: [
            for (final (i, v) in versions.reversed.indexed)
              OmniListRow(
                key: ValueKey('code-version-${v['number']}'),
                icon: Symbols.code_rounded,
                title: [
                  'Version ${v['number']}',
                  if (v['label'] case final String l) l,
                ].join(': '),
                subtitle: [
                  versionReasonWords('${v['reason']}'),
                  '${v['lines']} lines',
                  if (v['passed'] == true) 'passed the checks',
                  if (v['onBoard'] == true) 'on the board',
                ].join(' · '),
                dot: v['passed'] == true ? StatusKind.online : null,
                chevron: true,
                divider: i < versions.length - 1,
                onTap: () => unawaited(
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CodeVersionPage(
                        id: id,
                        version: (v['number'] as num).toInt(),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// One code version, read only, with Use on the bench.
class CodeVersionPage extends ConsumerWidget {
  const CodeVersionPage({super.key, required this.id, required this.version});

  final String id;
  final int version;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(projectCodeProvider((id: id, version: version)));
    final source = '${value.value?.version?['source'] ?? ''}';
    return DetailPage(
      title: 'Version $version',
      state: OmniLoad.of(
        value,
        onRetry: () =>
            ref.invalidate(projectCodeProvider((id: id, version: version))),
        error: 'This version did not load.',
      ),
      bottom: OmniActionBar(
        primary: OmniButton(
          key: const ValueKey('code-use'),
          label: 'Put it on the bench',
          icon: Symbols.construction_rounded,
          onPressed: () => unawaited(
            projectCall(ref, id, ProjectCalls.codeUse, {'version': version}),
          ),
        ),
      ),
      children: (context) => [
        SketchCodeView(key: const ValueKey('code-source'), source: source),
      ],
    );
  }
}
