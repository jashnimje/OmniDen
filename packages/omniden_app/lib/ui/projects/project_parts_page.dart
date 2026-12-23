/// A project's parts: every part the circuit holds and every part listed by
/// hand, each marked Have or Need from My parts, with the total cost and
/// the cost of what is still needed on top. The order list groups what is
/// still needed by supplier, and shares as a CSV a cart can read.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../api/project_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import 'my_parts_page.dart';
import 'part_sheet.dart';
import 'project_actions.dart';
import 'project_data.dart';

class ProjectPartsPage extends ConsumerWidget {
  const ProjectPartsPage({super.key, required this.id});

  final String id;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final container = containerOf(ref);
    final which = await pickPartKind(context, ref);
    if (which == null) return;
    await projectCallIn(container, id, ProjectCalls.partSet, which);
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, Json row) async {
    final container = containerOf(ref);
    final fields = await showPartSheet(
      context,
      title: '${row['name']}',
      countLabel: 'How many it needs',
      count: (row['count'] as num?)?.toInt(),
      price: row['price'] as num?,
      supplier: row['supplier'] as String?,
      supplierPart: row['supplierPart'] as String?,
      note: row['note'] as String?,
    );
    if (fields == null) return;
    final count = fields['count'] as int;
    await projectCallIn(container, id, ProjectCalls.partSet, {
      'kind': row['kind'],
      ...fields,
      'count': count < 1 ? 1 : count,
    });
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, Json row) async {
    final container = containerOf(ref);
    final yes = await confirm(
      context,
      title: 'Take ${row['name']} off the list?',
      body: (row['inCircuit'] as num? ?? 0) > 0
          ? 'It stays on the list at the circuit\'s count.'
          : 'It is no longer counted for this project.',
      action: 'Take it off',
      destructive: true,
    );
    if (yes) {
      await projectCallIn(container, id, ProjectCalls.partRemove, {
        'kind': row['kind'],
      });
    }
  }

  Future<void> _share(WidgetRef ref, String csv) =>
      ref.read(projectShareProvider)(utf8.encode(csv), 'order.csv', 'text/csv');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(projectPartsProvider(id));
    final parts = value.value;
    return ListPage(
      title: 'Parts',
      state: OmniLoad.of(
        value,
        onRetry: () => ref.invalidate(projectPartsProvider(id)),
        error: 'The parts did not load.',
      ),
      actions: [
        OmniIconAction(
          key: const ValueKey('parts-add'),
          icon: OmniIcons.add,
          label: 'Add a part',
          onPressed: () => unawaited(_add(context, ref)),
        ),
        OmniIconAction(
          key: const ValueKey('parts-mine'),
          icon: Symbols.inventory_2_rounded,
          label: 'My parts',
          onPressed: () => unawaited(
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const MyPartsPage()),
            ),
          ),
        ),
      ],
      children: (context) {
        if (parts == null) return const [];
        final need = parts.rows.where((r) => (r['need'] as int) > 0).length;
        return [
          OmniHeroCard(
            key: const ValueKey('parts-cost'),
            title: money(parts.total),
            subtitle: 'In all, with ${money(parts.stillNeeded)} still to buy',
            footer: parts.unpriced == 0
                ? null
                : parts.unpriced == 1
                ? '1 part has no price yet'
                : '${parts.unpriced} parts have no price yet',
            tone: HeroTone.plain,
          ),
          OmniSection(
            title: 'What it uses',
            count: '${parts.rows.length}',
            children: [
              OmniListGroup(
                children: [
                  for (final (i, r) in parts.rows.indexed)
                    OmniListRow(
                      key: ValueKey('part-${r['kind']}'),
                      icon: r['status'] == 'have'
                          ? OmniIcons.check
                          : Symbols.shopping_cart_rounded,
                      title: '${r['name']}',
                      subtitle: [
                        '${r['count']} needed',
                        r['status'] == 'have'
                            ? 'Have'
                            : 'Need ${r['need']} more',
                        if (r['notInCircuit'] == true) 'not in the circuit yet',
                        if (r['price'] case final num p) '${money(p)} each',
                      ].join(' · '),
                      dot: r['status'] == 'have'
                          ? StatusKind.online
                          : StatusKind.warning,
                      trailing: r['listed'] == true
                          ? OmniIconAction(
                              key: ValueKey('part-remove-${r['kind']}'),
                              icon: OmniIcons.remove,
                              label: 'Take ${r['name']} off the list',
                              onPressed: () =>
                                  unawaited(_remove(context, ref, r)),
                            )
                          : null,
                      divider: i < parts.rows.length - 1,
                      onTap: () => unawaited(_edit(context, ref, r)),
                    ),
                ],
              ),
            ],
          ),
          OmniSection(
            title: 'To buy',
            count: '$need',
            children: [
              if (parts.groups.isEmpty)
                const OmniEmptyState(
                  key: ValueKey('parts-all-here'),
                  icon: OmniIcons.check,
                  title: 'Everything is on hand',
                  compact: true,
                )
              else ...[
                for (final g in parts.groups)
                  OmniCard(
                    key: ValueKey('order-${g['supplier'] ?? 'none'}'),
                    title: '${g['supplier'] ?? 'No supplier yet'}',
                    trailing:
                        (g['items'] as List).any(
                          (i) => (i as Map)['price'] != null,
                        )
                        ? Text(
                            money(g['total'] as num),
                            style: OmniText.bodyStrong,
                          )
                        : null,
                    child: OmniFlow(
                      children: [
                        for (final item in g['items'] as List)
                          Text(
                            '${(item as Map)['count']} x ${item['name']}'
                            '${item['supplierPart'] == null ? '' : ' (${item['supplierPart']})'}',
                            style: OmniText.bodySmall,
                          ),
                      ],
                    ),
                  ),
                OmniButton(
                  key: const ValueKey('parts-bought'),
                  label: 'Mark as bought',
                  icon: OmniIcons.check,
                  onPressed: () =>
                      unawaited(projectCall(ref, id, ProjectCalls.bought)),
                ),
                OmniButton.ghost(
                  key: const ValueKey('parts-share-order'),
                  label: 'Share the order list',
                  icon: OmniIcons.upload,
                  onPressed: () => unawaited(_share(ref, parts.csv)),
                ),
              ],
            ],
          ),
        ];
      },
    );
  }
}
