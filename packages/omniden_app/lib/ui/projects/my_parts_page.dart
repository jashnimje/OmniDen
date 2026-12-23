/// My parts: the one list of parts the home has on hand, with how many,
/// the price and the supplier. The lessons mark a part as had from it, and
/// every project reads Have and Need from it.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../api/project_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import 'part_sheet.dart';
import 'project_data.dart';

/// The page's title, on Make and here.
const myPartsTitle = 'My parts';

class MyPartsPage extends ConsumerWidget {
  const MyPartsPage({super.key});

  /// Takes the [container]: the sheet that asked has closed by now, and
  /// the page may have too.
  Future<void> _set(ProviderContainer container, Json args) async {
    await callEngineIn(container, PartsCalls.set, args);
    container.invalidate(myPartsProvider);
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final container = containerOf(ref);
    final which = await pickPartKind(context, ref);
    if (which == null || !context.mounted) return;
    final fields = await showPartSheet(
      context,
      title: '${which['name'] ?? 'A part'}',
      countLabel: 'How many you have',
    );
    if (fields == null) return;
    await _set(container, {...which, ...fields});
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, StockView s) async {
    final fields = await showPartSheet(
      context,
      title: s.name,
      countLabel: 'How many you have',
      count: s.count,
      price: s.price,
      supplier: s.supplier,
      supplierPart: s.supplierPart,
      note: s.note,
      removable: true,
    );
    if (fields == null || !context.mounted) return;
    if (fields == removePart) return _remove(context, ref, s);
    await _set(containerOf(ref), {'kind': s.kind, ...fields});
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, StockView s) async {
    final container = containerOf(ref);
    final yes = await confirm(
      context,
      title: 'Take ${s.name} off My parts?',
      body: 'Its count, price and supplier are forgotten.',
      action: 'Take it off',
      destructive: true,
    );
    if (!yes) return;
    await callEngineIn(container, PartsCalls.remove, {'kind': s.kind});
    container.invalidate(myPartsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(myPartsProvider);
    final parts = value.value ?? const <StockView>[];
    return ListPage(
      title: myPartsTitle,
      state: OmniLoad.of(
        value,
        isEmpty: (p) => p.isEmpty,
        onRetry: () => ref.invalidate(myPartsProvider),
        error: 'My parts did not load.',
      ),
      actions: [
        OmniIconAction(
          key: const ValueKey('my-parts-add'),
          icon: OmniIcons.add,
          label: 'Add a part',
          onPressed: () => unawaited(_add(context, ref)),
        ),
      ],
      empty: OmniEmptyState(
        key: const ValueKey('my-parts-none'),
        icon: Symbols.inventory_2_rounded,
        title: 'No parts yet',
        message:
            'List the parts on your desk, with how many you have. Lessons and '
            'projects mark what you have from this list.',
        action: OmniButton(
          key: const ValueKey('my-parts-add-empty'),
          label: 'Add a part',
          icon: OmniIcons.add,
          expand: false,
          onPressed: () => unawaited(_add(context, ref)),
        ),
      ),
      children: (context) => [
        OmniListGroup(
          children: [
            for (final (i, s) in parts.indexed)
              OmniListRow(
                key: ValueKey('my-part-${s.kind}'),
                icon: Symbols.memory_rounded,
                title: s.name,
                subtitle: [
                  s.count == 0 ? 'None on hand' : '${s.count} on hand',
                  if (s.price case final p?) '${money(p)} each',
                  ?s.supplier,
                ].join(' · '),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OmniIconAction(
                      key: ValueKey('my-part-less-${s.kind}'),
                      icon: OmniIcons.remove,
                      label: 'One fewer ${s.name}',
                      onPressed: s.count == 0
                          ? null
                          : () => unawaited(
                              _set(containerOf(ref), {
                                'kind': s.kind,
                                'add': -1,
                              }),
                            ),
                    ),
                    OmniIconAction(
                      key: ValueKey('my-part-more-${s.kind}'),
                      icon: OmniIcons.add,
                      label: 'One more ${s.name}',
                      onPressed: () => unawaited(
                        _set(containerOf(ref), {'kind': s.kind, 'add': 1}),
                      ),
                    ),
                  ],
                ),
                divider: i < parts.length - 1,
                onTap: () => unawaited(_edit(context, ref, s)),
              ),
          ],
        ),
      ],
    );
  }
}
