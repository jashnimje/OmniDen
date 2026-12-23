import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/clock.dart' show hour12Provider;
import '../../state/providers.dart';
import '../../api/removed_calls.dart';
import '../../api/rule_calls.dart' show RuleCalls;
import '../design/design.dart';
import 'automations_state.dart';
import 'dialogs.dart' show whenInline;

/// Everything removed lately that can be put back, of every kind, newest
/// first, from removed.list: automations, scenes and links, rooms, pins,
/// map areas, saved values and the rest.
final removedAutomationsProvider = FutureProvider.autoDispose<List<Json>>((
  ref,
) async {
  final r = await ref.watch(engineClientProvider).call(RemovedCalls.list);
  if (r['ok'] != true) throw StateError('removed.list failed');
  return [
    for (final row in r['removed'] as List? ?? const [])
      if (row is Map) Map<String, Object?>.from(row),
  ];
});

/// The icon of a removed row's kind.
IconData removedIcon(Object? kind) => switch (kind) {
  'scene' => OmniIcons.scene,
  'room' => OmniIcons.room,
  'pin' => OmniIcons.board,
  'area' => OmniIcons.place,
  'value' => OmniIcons.storage,
  'movingScene' => OmniIcons.light,
  'template' => OmniIcons.autoAwesome,
  'webhook' || 'broker' => OmniIcons.network,
  _ => OmniIcons.automations,
};

/// A removed row's kind in words, for its subtitle.
String removedKindWords(Object? kind) => switch (kind) {
  'scene' => 'Scene',
  'link' => 'Link',
  'room' => 'Room',
  'pin' => 'Pin',
  'area' => 'Area on the map',
  'value' => 'Saved value',
  'movingScene' => 'Moving scene',
  'template' => 'Template',
  'webhook' => 'Webhook',
  'broker' => 'Message broker',
  _ => 'Automation',
};

/// How many days [keptUntil] is away, counting a part day as a day.
int daysLeft(DateTime keptUntil, {DateTime? now}) {
  final left = keptUntil.difference(now ?? DateTime.now());
  if (left.isNegative) return 0;
  return (left.inMinutes / Duration.minutesPerDay).ceil();
}

/// "3 days left", "1 day left", "Goes today".
String daysLeftWords(int days) => switch (days) {
  0 => 'Goes today',
  1 => '1 day left',
  _ => '$days days left',
};

/// Opens Recently removed.
Future<void> openRecentlyRemoved(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const RemovedPage()));

/// Recently removed: each thing removed lately, of every kind, when, and
/// how long it is kept, with Restore. A restored one comes back as it was,
/// with what used it.
class RemovedPage extends ConsumerStatefulWidget {
  const RemovedPage({super.key});

  @override
  ConsumerState<RemovedPage> createState() => _RemovedPageState();
}

class _RemovedPageState extends ConsumerState<RemovedPage> {
  final _restoring = <String>{};

  Future<void> _restore(Json row) async {
    final id = '${row['id']}';
    final key = '${row['kind']}.$id';
    final name = '${row['name'] ?? id}';
    final kind = row['kind'];
    final undo =
        undoOf(row) ??
        (kind == null ||
                kind == 'automation' ||
                kind == 'scene' ||
                kind == 'link'
            ? (command: RuleCalls.unremove, args: {'id': id})
            : (command: RemovedCalls.restore, args: {'kind': kind, 'id': id}));
    setState(() => _restoring.add(key));
    final reply = await callEngine(ref, undo.command, undo.args);
    if (!mounted) return;
    setState(() => _restoring.remove(key));
    // callEngine has said why it could not, such as a room of that name
    // added since.
    if (reply['ok'] != true) return;
    showMessage('$name is back, as it was.');
    ref.invalidate(removedAutomationsProvider);
    final devices = ref.read(devicesProvider.notifier);
    await ref.read(automationsProvider.notifier).refresh();
    await devices.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final removed = ref.watch(removedAutomationsProvider);
    return ListPage(
      title: 'Recently removed',
      state: OmniLoad.of(
        removed,
        isEmpty: (v) => v.isEmpty,
        onRetry: () => ref.invalidate(removedAutomationsProvider),
        error: 'What was removed did not load.',
      ),
      empty: const OmniEmptyState(
        key: ValueKey('removed-empty'),
        icon: OmniIcons.automations,
        title: 'Nothing removed lately',
        message:
            'An automation, a room, a pin or anything else you remove stays '
            'here for a while, so you can put it back.',
      ),
      children: (context) => [
        Text(
          'Restore puts it back as it was, with what used it.',
          style: OmniText.captionOf(context),
        ),
        OmniListGroup.collection(
          children: [for (final row in removed.requireValue) _row(row)],
        ),
      ],
    );
  }

  Widget _row(Json row) {
    final id = '${row['id']}';
    final removedAt = DateTime.tryParse('${row['removedAt']}')?.toLocal();
    final keptUntil = DateTime.tryParse('${row['keptUntil']}')?.toLocal();
    return OmniListRow(
      key: ValueKey('removed-$id'),
      icon: removedIcon(row['kind']),
      title: '${row['name'] ?? id}',
      subtitle: [
        removedKindWords(row['kind']),
        if (removedAt != null)
          'Removed ${whenInline(removedAt, hour12: ref.watch(hour12Provider))}',
        if (keptUntil != null) daysLeftWords(daysLeft(keptUntil)),
      ].join(' · '),
      trailing: TextButton(
        key: ValueKey('restore-$id'),
        onPressed: _restoring.contains('${row['kind']}.$id')
            ? null
            : () => _restore(row),
        style: TextButton.styleFrom(
          minimumSize: const Size(OmniSpace.target, OmniSpace.target),
        ),
        child: Text('Restore', semanticsLabel: 'Restore ${row['name'] ?? id}'),
      ),
    );
  }
}
