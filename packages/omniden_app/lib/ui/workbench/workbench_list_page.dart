/// Make -> Workbench: the circuits saved on the workbench, newest first,
/// with New. A lesson or a sample opens here as a copy, so the lesson
/// itself never changes.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_sim/omniden_sim.dart' show boardById, boards;

import '../../api/sim_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import 'workbench_page.dart';

/// The saved circuits, as `sim.list` gives them.
final workbenchListProvider = FutureProvider.autoDispose<List<Json>>((
  ref,
) async {
  final r = await ref.read(engineClientProvider).call(SimCalls.list);
  if (r['ok'] != true) throw Exception(errorMessage(r));
  return [
    for (final c in r['circuits'] as List? ?? const [])
      (c as Map).cast<String, Object?>(),
  ];
});

/// The workbench's one name: the row on Make, this page and the bench
/// itself before a circuit opens.
const workbenchTitle = 'Workbench';

/// Boards the workbench can run a program on: every board the simulator
/// has, the ones with a chip model running the compiled program and the
/// rest running the sketch on the interpreter.
final workbenchBoards = {for (final b in boards.values) b.id: b.name};

/// Makes a circuit with [args] and opens it on the workbench.
Future<void> openNewOnWorkbench(
  BuildContext context,
  WidgetRef ref,
  Json args,
) async {
  final container = containerOf(ref);
  final r = await callEngineIn(container, SimCalls.create, args);
  if (r['ok'] != true || !context.mounted) return;
  final id = '${(r['circuit'] as Map)['id']}';
  container.invalidate(workbenchListProvider);
  await ToolPage.open<void>(context, (_) => WorkbenchPage(id: id));
  container.invalidate(workbenchListProvider);
}

/// "Open in the workbench", under a lesson's or a sample's simulator.
class OpenOnWorkbench extends ConsumerWidget {
  const OpenOnWorkbench({super.key, required this.args});

  /// What `sim.new` copies: `{lesson}` or `{circuit, name, program}`.
  final Json Function() args;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: OmniButton.ghost(
      label: 'Open in the workbench',
      icon: Symbols.construction_rounded,
      expand: false,
      onPressed: () => unawaited(openNewOnWorkbench(context, ref, args())),
    ),
  );
}

class WorkbenchListPage extends ConsumerWidget {
  const WorkbenchListPage({super.key});

  /// A new circuit opens straight away: the engine names it "Circuit 1"
  /// or the next free number, on the board used last. Rename and the
  /// board are on the bench's More menu.
  Future<void> _new(BuildContext context, WidgetRef ref) =>
      openNewOnWorkbench(context, ref, const {});

  Future<void> _remove(BuildContext context, WidgetRef ref, Json c) async {
    final container = containerOf(ref);
    final yes = await confirm(
      context,
      title: 'Delete ${c['name']}?',
      body:
          'The circuit and its wiring are deleted. A lesson it was copied '
          'from stays as it is.',
      action: 'Delete',
      destructive: true,
    );
    if (!yes) return;
    await callEngineIn(container, SimCalls.remove, {'id': c['id']});
    container.invalidate(workbenchListProvider);
  }

  Future<void> _rename(BuildContext context, WidgetRef ref, Json c) async {
    final container = containerOf(ref);
    final name = await showPromptSheet(
      context,
      title: 'Rename the circuit',
      label: 'Name',
      initial: '${c['name']}',
    );
    if (name == null || name.isEmpty) return;
    await callEngineIn(container, SimCalls.rename, {
      'id': c['id'],
      'name': name,
    });
    container.invalidate(workbenchListProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(workbenchListProvider);
    final circuits = list.value ?? const <Json>[];
    return ListPage(
      title: workbenchTitle,
      state: list.isLoading && !list.hasValue
          ? const OmniLoad.loading()
          : list.hasError
          ? OmniLoad.error(
              'The saved circuits did not load.',
              () => ref.invalidate(workbenchListProvider),
            )
          : circuits.isEmpty
          ? const OmniLoad.empty()
          : const OmniLoad.data(),
      actions: [
        OmniIconAction(
          key: const ValueKey('workbench-new'),
          icon: OmniIcons.add,
          label: 'New circuit',
          onPressed: () => unawaited(_new(context, ref)),
        ),
      ],
      empty: OmniEmptyState(
        key: const ValueKey('workbench-none'),
        icon: Symbols.construction_rounded,
        title: 'No circuits yet',
        message:
            'Build any circuit on a breadboard and run it, or open a lesson '
            'here to change its wiring.',
        action: OmniButton(
          key: const ValueKey('workbench-new-empty'),
          label: 'New circuit',
          icon: OmniIcons.add,
          expand: false,
          onPressed: () => unawaited(_new(context, ref)),
        ),
      ),
      children: (context) => [
        for (final (i, c) in circuits.indexed)
          OmniListRow(
            key: ValueKey('workbench-circuit-${c['id']}'),
            icon: Symbols.developer_board_rounded,
            title: '${c['name']}',
            subtitle: [
              boardById('${c['board']}')?.name ?? '${c['board']}',
              _count(c['parts'], 'part'),
              _count(c['wires'], 'wire'),
              if (c['from'] case final String from) 'from $from',
            ].join(' · '),
            subtitleLines: 2,
            // Rename and Delete in reach, not only behind a long press.
            trailing: PopupMenuButton<String>(
              key: ValueKey('workbench-circuit-more-${c['id']}'),
              tooltip: 'More for ${c['name']}',
              icon: const Icon(OmniIcons.more),
              onSelected: (v) => unawaited(
                v == 'rename'
                    ? _rename(context, ref, c)
                    : _remove(context, ref, c),
              ),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  key: ValueKey('workbench-circuit-rename'),
                  value: 'rename',
                  child: Text('Rename'),
                ),
                PopupMenuItem(
                  key: ValueKey('workbench-circuit-delete'),
                  value: 'delete',
                  child: Text('Delete'),
                ),
              ],
            ),
            divider: i < circuits.length - 1,
            onTap: () async {
              final container = containerOf(ref);
              await ToolPage.open<void>(
                context,
                (_) => WorkbenchPage(id: '${c['id']}'),
              );
              container.invalidate(workbenchListProvider);
            },
            onLongPress: () => unawaited(_remove(context, ref, c)),
          ),
      ],
    );
  }
}

/// "1 part", "3 parts".
String _count(Object? n, String what) {
  final count = (n as num?)?.toInt() ?? 0;
  return '$count $what${count == 1 ? '' : 's'}';
}
