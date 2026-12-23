import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/engine_calls.dart';
import '../../api/home_view_calls.dart';
import '../../state/providers.dart';
import '../automations/automations_state.dart' show automationsProvider;
import '../automations/rule_editor.dart' show openRuleEditor;
import '../design/design.dart';
import '../home/home_extras.dart' show homeViewProvider;

/// After an add: two filled-in automations for its kind, each opening the
/// editor to check and save, and the devices it could stand in for, each
/// with the automations that would move to it. Skip closes it. When there
/// is nothing to offer it only says the device was added.
Future<void> showAddedNext(
  NavigatorState navigator, {
  required String id,
  required String name,
}) async {
  final calls = ProviderScope.containerOf(
    navigator.context,
    listen: false,
  ).read(homeViewProvider);
  final results = await Future.wait([
    calls.ideasFor(id),
    calls.standInOffers(id),
  ]);
  final ideas = results[0]['ok'] == true
      ? HomeViewCalls.rows(results[0]['ideas'])
      : const <Json>[];
  final offers = results[1]['ok'] == true
      ? HomeViewCalls.rows(results[1]['offers'])
      : const <Json>[];
  if (!navigator.mounted) return;
  if (ideas.isEmpty && offers.isEmpty) {
    showMessage('Added $name');
    return;
  }
  await showOmniSheet<void>(
    navigator.context,
    builder: (_) =>
        _AddedNext(id: id, name: name, ideas: ideas, offers: offers),
  );
}

class _AddedNext extends ConsumerWidget {
  const _AddedNext({
    required this.id,
    required this.name,
    required this.ideas,
    required this.offers,
  });

  final String id;
  final String name;
  final List<Json> ideas;
  final List<Json> offers;

  Future<void> _standIn(BuildContext context, WidgetRef ref, Json o) async {
    final from = '${o['from']}';
    final automations = ref.read(automationsProvider.notifier);
    final r = await ref.read(homeViewProvider).replaceDevice(from, id);
    if (r['ok'] != true) {
      showMessage(errorMessage(r));
      return;
    }
    final failed = HomeViewCalls.rows(r['cannot']);
    showMessage(
      failed.isEmpty
          ? '${r['message']}'
          : '${r['message']}. Not moved: ${_named(failed)}',
    );
    await automations.refresh();
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => SheetTemplate(
    title: '$name is added',
    subtitle: 'What people usually do next. Each one opens for you to check',
    secondaryLabel: 'Skip',
    onSecondary: () => Navigator.of(context).pop(),
    children: (context) => [
      if (offers.isNotEmpty)
        OmniSection(
          title: 'Use it in place of',
          children: [
            for (final (i, o) in offers.indexed)
              OmniListRow(
                key: ValueKey('stand-in-${o['from']}'),
                icon: OmniIcons.retry,
                title: '${o['words']}',
                subtitle: [
                  for (final a in HomeViewCalls.rows(o['automations']))
                    '${a['name']}',
                ].join(', '),
                chevron: true,
                divider: i < offers.length - 1,
                onTap: () => _standIn(context, ref, o),
              ),
          ],
        ),
      if (ideas.isNotEmpty)
        OmniSection(
          title: 'Make it do something',
          children: [
            for (final (i, idea) in ideas.indexed)
              OmniListRow(
                key: ValueKey('added-idea-$i'),
                icon: OmniIcons.automations,
                title: '${idea['name']}',
                subtitle: '${idea['description'] ?? ''}',
                chevron: true,
                divider: i < ideas.length - 1,
                onTap: () {
                  Navigator.of(context).pop();
                  unawaited(
                    openRuleEditor(
                      context,
                      spec: Map<String, Object?>.from(idea['spec'] as Map),
                    ),
                  );
                },
              ),
          ],
        ),
    ],
  );
}

/// What removing a device does: Cancel, Use another device in its place,
/// or Remove.
enum RemoveChoice { cancel, standIn, remove }

/// Asks how to remove [d]: its automations can move to another device of
/// the same kind first, so they keep working.
Future<RemoveChoice> askRemoveDevice(BuildContext context, DeviceView d) =>
    askChoice<RemoveChoice>(
      context,
      title: 'Remove ${d.name}?',
      body:
          'Its history is deleted. Automations that use it stop working, '
          'unless another device takes its place in them.',
      answers: const [
        (
          label: 'Cancel',
          value: RemoveChoice.cancel,
          kind: OmniButtonKind.ghost,
          key: ValueKey('confirm-cancel'),
        ),
        (
          label: 'Use another device',
          value: RemoveChoice.standIn,
          kind: OmniButtonKind.ghost,
          key: ValueKey('remove-stand-in'),
        ),
        (
          label: 'Remove',
          value: RemoveChoice.remove,
          kind: OmniButtonKind.destructive,
          key: ValueKey('confirm'),
        ),
      ],
    );

/// Picks the device that takes [d]'s place, then moves [d]'s automations
/// to it, after saying how many change. True once they moved.
Future<bool> pickStandIn(
  BuildContext context,
  WidgetRef ref,
  DeviceView d,
) async {
  final others = [
    for (final j in ref.read(devicesProvider).value ?? const <Json>[])
      if (j['id'] != d.id && j['category'] == d.json['category']) j,
  ];
  if (others.isEmpty) {
    showMessage('There is no other device of this kind to use instead');
    return false;
  }
  final to = await showPickerSheet<String>(
    context,
    title: 'Use which device in its place?',
    subtitle: 'Its automations and scenes use this one instead',
    sections: [
      PickerSection([
        for (final o in others)
          PickerItem(
            key: ValueKey('stand-in-pick-${o['id']}'),
            value: '${o['id']}',
            title: '${o['name']}',
            subtitle: o['room'] as String?,
          ),
      ]),
    ],
  );
  if (to == null || !context.mounted) return false;
  final calls = ref.read(homeViewProvider);
  final automations = ref.read(automationsProvider.notifier);
  final preview = await calls.replaceDevice(d.id, to, dryRun: true);
  if (preview['ok'] != true) {
    showMessage(errorMessage(preview));
    return false;
  }
  final changes = HomeViewCalls.rows(preview['automations']);
  // What cannot move, because the other device lacks a part of it, stays
  // on this device and turns off with it, so the person hears that first.
  final stuck = HomeViewCalls.rows(preview['cannot']);
  if (changes.isEmpty && stuck.isEmpty) {
    showMessage('No automation uses ${d.name}');
    return true;
  }
  if (!context.mounted) return false;
  final stays = stuck.isEmpty
      ? ''
      : 'These cannot move and turn off when ${d.name} goes: '
            '${_named(stuck)}.';
  final ok = await confirm(
    context,
    title: changes.isEmpty
        ? 'None of its automations can move'
        : '${preview['message']}?',
    body: [
      if (changes.isNotEmpty)
        '${[for (final a in changes) '${a['name']}'].join(', ')}.',
      if (stays.isNotEmpty) stays,
    ].join('\n\n'),
    action: changes.isEmpty ? 'Remove anyway' : 'Use it',
  );
  if (!ok) return false;
  if (changes.isEmpty) return true;
  final r = await calls.replaceDevice(d.id, to);
  if (r['ok'] != true) {
    showMessage(errorMessage(r));
    return false;
  }
  final failed = HomeViewCalls.rows(r['cannot']);
  if (failed.isNotEmpty) {
    showMessage('${r['message']}. Not moved: ${_named(failed)}');
    await automations.refresh();
    return true;
  }
  showMessage('${r['message']}');
  await automations.refresh();
  return true;
}

/// "Evening (needs brightness), Wake up" from the engine's `cannot` rows.
String _named(List<Map<String, Object?>> rows) => [
  for (final a in rows)
    a['why'] is String ? '${a['name']} (${a['why']})' : '${a['name']}',
].join(', ');
