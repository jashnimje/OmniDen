import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/engine_calls.dart' show DeviceView;
import '../../api/home_view_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import '../devices/device_text.dart' show powerOf;
import '../devices/open_device.dart' show openDevice;

/// The calls behind Home's kinds, layout, suggested favourite and the rest.
final homeViewProvider = Provider<HomeViewCalls>(
  (ref) => HomeViewCalls(ref.watch(engineClientProvider)),
);

/// The automations kept as drafts, newest first (Decision 12).
final draftsProvider = FutureProvider<List<Json>>((ref) async {
  final r = await ref.watch(homeViewProvider).drafts();
  if (r['ok'] != true) return const [];
  return HomeViewCalls.rows(r['drafts']);
});

/// One chip of Home's row of kinds: "Lights, 2 on", "Doors, all shut".
typedef HomeKind = ({String kind, String label, List<String> ids, int on});

/// Home's row of kinds, read again whenever the devices change. Empty when
/// the engine has none, or cannot say.
final homeKindsProvider = FutureProvider<List<HomeKind>>((ref) async {
  ref.watch(devicesProvider);
  final r = await ref.watch(homeViewProvider).kinds();
  if (r['ok'] != true) return const [];
  return [
    for (final k in HomeViewCalls.rows(r['kinds']))
      (
        kind: '${k['kind']}',
        label: '${k['label']}',
        ids: [
          for (final i in k['ids'] as List? ?? const [])
            if (i is String) i,
        ],
        on: ((k['on'] ?? k['open']) as List?)?.length ?? 0,
      ),
  ];
});

/// Home's sections in the person's order and the tiles made wide.
typedef HomeLayout = ({List<String> sections, Set<String> wide});

/// The order a new home shows its sections in.
const defaultHomeSections = [
  'favourites',
  'scenes',
  'rooms',
  'energy',
  'activity',
];

final homeLayoutProvider = FutureProvider<HomeLayout>((ref) async {
  final r = await ref.watch(homeViewProvider).layout();
  if (r['ok'] != true) {
    return (sections: defaultHomeSections, wide: const <String>{});
  }
  return (
    sections: [
      for (final s in r['sections'] as List? ?? defaultHomeSections)
        if (defaultHomeSections.contains(s)) '$s',
    ],
    wide: {
      for (final w in r['wide'] as List? ?? const [])
        if (w is String) w,
    },
  );
});

/// The section names a person reads.
String homeSectionName(String id) => switch (id) {
  'favourites' => 'Favourites',
  'scenes' => 'Scenes',
  'rooms' => 'Rooms',
  'energy' => 'Energy',
  'activity' => 'Activity',
  _ => id,
};

/// Each kind chip of Home's status row, opening that kind by room.
List<Widget> homeKindChips(BuildContext context, WidgetRef ref) => [
  for (final k in ref.watch(homeKindsProvider).value ?? const <HomeKind>[])
    OmniStatusChip(
      key: ValueKey('chip-kind-${k.kind}'),
      label: k.label,
      dot: k.kind == 'doors' && k.on > 0 ? StatusKind.warning : null,
      onTap: k.ids.isEmpty
          ? null
          : () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => KindPage(kind: k))),
    ),
];

/// One kind across every room: the devices of that kind under their
/// rooms, each with its state, and All off for lights.
class KindPage extends ConsumerWidget {
  const KindPage({super.key, required this.kind});

  final HomeKind kind;

  static String titleOf(String kind) => switch (kind) {
    'lights' => 'Lights',
    'doors' => 'Doors and windows',
    'energy' => 'Energy today',
    _ => 'Devices',
  };

  Future<void> _allOff(WidgetRef ref) async {
    final container = containerOf(ref);
    final r = await container.read(homeViewProvider).allLightsOff();
    if (r['ok'] != true) {
      showMessage(errorMessage(r));
      return;
    }
    final off = r['off'] as int? ?? 0;
    showMessage(off == 0 ? 'Every light was off' : 'Turned $off off');
    container.invalidate(homeKindsProvider);
    await container.read(devicesProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = [
      for (final j in ref.watch(devicesProvider).value ?? const <Json>[])
        if (kind.ids.contains(j['id'])) j,
    ];
    final rooms = <String, List<Json>>{};
    for (final d in devices) {
      rooms.putIfAbsent('${d['room'] ?? 'No room'}', () => []).add(d);
    }
    final live = ref
        .watch(homeKindsProvider)
        .value
        ?.where((k) => k.kind == kind.kind)
        .firstOrNull;
    return ListPage(
      title: titleOf(kind.kind),
      children: (context) => [
        if (kind.kind == 'lights')
          OmniButton.ghost(
            key: const ValueKey('kind-all-off'),
            label: 'All off',
            icon: OmniIcons.power,
            onPressed: (live?.on ?? kind.on) == 0 ? null : () => _allOff(ref),
          ),
        for (final MapEntry(key: room, value: list) in rooms.entries)
          OmniSection(
            title: room,
            children: [
              for (final (i, d) in list.indexed)
                OmniListRow(
                  key: ValueKey('kind-row-${d['id']}'),
                  title: '${d['name']}',
                  subtitle: _words(d),
                  chevron: true,
                  onTap: () => openDevice(context, '${d['id']}'),
                  divider: i < list.length - 1,
                ),
            ],
          ),
      ],
    );
  }

  /// The device's state as Devices says it: on or off by its own switch's
  /// state key (a bulb keeps it under `state`, not `power`), open or shut,
  /// or not answering.
  static String _words(Json d) {
    if (d['online'] == false) return 'Not answering';
    if (powerOf(DeviceView(d)) case final on?) return on ? 'On' : 'Off';
    final state = d['state'];
    if (state is Map) {
      for (final key in ['contact', 'open']) {
        if (state[key] case final bool b) return b ? 'Open' : 'Shut';
      }
    }
    return 'Not read yet';
  }
}

/// Arranges Home: its sections dragged into order, each with Move up and
/// Move down for a screen reader, and which favourites show wide. Nothing
/// on Home switches while it is open.
Future<void> showArrangeHome(BuildContext context, List<Json> favourites) =>
    showOmniSheet<void>(
      context,
      builder: (_) => _ArrangeHome(favourites: favourites),
    );

class _ArrangeHome extends ConsumerStatefulWidget {
  const _ArrangeHome({required this.favourites});

  final List<Json> favourites;

  @override
  ConsumerState<_ArrangeHome> createState() => _ArrangeHomeState();
}

class _ArrangeHomeState extends ConsumerState<_ArrangeHome> {
  /// The layout as arranged here, ahead of the engine's answer, so a second
  /// drag or switch starts from the first one rather than undoing it.
  HomeLayout? _arranged;

  /// The saves, one after another, in the order they were made.
  var _saving = Future<void>.value();

  void _save(HomeLayout from, {List<String>? sections, Set<String>? wide}) {
    setState(
      () => _arranged = (
        sections: sections ?? from.sections,
        wide: wide ?? from.wide,
      ),
    );
    final api = ref.read(homeViewProvider);
    // Home reloads its layout after the sheet has closed too.
    final container = ProviderScope.containerOf(context, listen: false);
    _saving = _saving.then((_) async {
      final r = await api.setLayout(sections: sections, wide: wide?.toList());
      if (r['ok'] != true) {
        showMessage(errorMessage(r));
        if (mounted) setState(() => _arranged = null);
      }
      container.invalidate(homeLayoutProvider);
    });
    unawaited(_saving);
  }

  @override
  Widget build(BuildContext context) {
    final favourites = widget.favourites;
    final layout =
        _arranged ??
        ref.watch(homeLayoutProvider).value ??
        (sections: defaultHomeSections, wide: const <String>{});
    final sections = layout.sections;
    void move(int from, int to) {
      if (to < 0 || to >= sections.length || from == to) return;
      final next = [...sections];
      next.insert(to, next.removeAt(from));
      _save(layout, sections: next);
    }

    return SheetTemplate(
      title: 'Arrange Home',
      subtitle:
          'Drag the sections into the order you want. Nothing switches '
          'while you arrange',
      children: (context) => [
        ReorderableListView(
          key: const ValueKey('arrange-sections'),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderItem: move,
          children: [
            for (final (i, s) in sections.indexed)
              Semantics(
                key: ValueKey('arrange-$s'),
                customSemanticsActions: {
                  if (i > 0)
                    CustomSemanticsAction(
                      label: 'Move ${homeSectionName(s)} up',
                    ): () =>
                        move(i, i - 1),
                  if (i < sections.length - 1)
                    CustomSemanticsAction(
                      label: 'Move ${homeSectionName(s)} down',
                    ): () =>
                        move(i, i + 1),
                },
                child: OmniListRow(
                  title: homeSectionName(s),
                  divider: i < sections.length - 1,
                  trailing: ReorderableDragStartListener(
                    key: ValueKey('arrange-handle-$s'),
                    index: i,
                    child: SizedBox.square(
                      dimension: OmniTarget.min,
                      child: Icon(
                        OmniIcons.drag,
                        color: OmniPalette.of(context).muted,
                        semanticLabel: 'Drag to move ${homeSectionName(s)}',
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (favourites.isNotEmpty)
          OmniSection(
            title: 'Wide tiles',
            children: [
              for (final d in favourites)
                OmniSwitchRow(
                  key: ValueKey('arrange-wide-${d['id']}'),
                  title: '${d['name']}',
                  subtitle: 'Two columns wide in Favourites',
                  value: layout.wide.contains(d['id']),
                  onChanged: (on) => _save(
                    layout,
                    wide: on
                        ? {...layout.wide, '${d['id']}'}
                        : ({...layout.wide}..remove(d['id'])),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// A device used most days that is not a favourite, as one card's words.
typedef FavouriteSuggestion = ({String id, String words, String why});

final favouriteSuggestionProvider = FutureProvider<FavouriteSuggestion?>((
  ref,
) async {
  final r = await ref.watch(homeViewProvider).suggestion();
  final s = r['suggestion'];
  if (r['ok'] != true || s is! Map) return null;
  return (id: '${s['id']}', words: '${s['words']}', why: '${s['why'] ?? ''}');
});

/// "Add Living room TV to Favourites?" with Add and Not now. Nothing is
/// starred or moved without a tap.
class FavouriteSuggestionCard extends ConsumerWidget {
  const FavouriteSuggestionCard({super.key});

  Future<void> _add(WidgetRef ref, FavouriteSuggestion s) async {
    final container = containerOf(ref);
    final done = await ref
        .read(engineApiProvider)
        .organizeDevice(s.id, favourite: true);
    if (done.ok) await container.read(devicesProvider.notifier).refresh();
    container.invalidate(favouriteSuggestionProvider);
  }

  Future<void> _notNow(WidgetRef ref, FavouriteSuggestion s) async {
    final container = containerOf(ref);
    final r = await container.read(homeViewProvider).dismissSuggestion(s.id);
    if (r['ok'] != true) showMessage(errorMessage(r));
    container.invalidate(favouriteSuggestionProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(favouriteSuggestionProvider).value;
    if (s == null) return const SizedBox.shrink();
    return OmniCard(
      key: const ValueKey('favourite-suggestion'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(s.words, style: OmniText.bodyStrong),
          ),
          if (s.why.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: OmniGap.text),
              child: Text(s.why, style: OmniText.bodyMedium),
            ),
          const SizedBox(height: OmniGap.inline),
          Wrap(
            spacing: OmniGap.inline,
            runSpacing: OmniGap.inline,
            children: [
              OmniButton(
                key: const ValueKey('favourite-suggestion-add'),
                label: 'Add',
                icon: OmniIcons.star,
                expand: false,
                onPressed: () => _add(ref, s),
              ),
              OmniButton.ghost(
                key: const ValueKey('favourite-suggestion-not-now'),
                label: 'Not now',
                expand: false,
                onPressed: () => _notNow(ref, s),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What a look on the network found that is not in the home yet, read
/// once a session after Home has devices.
final foundNearbyProvider = FutureProvider<List<Json>>((ref) async {
  final r = await ref.watch(homeViewProvider).found();
  if (r['ok'] != true) return const [];
  return HomeViewCalls.rows(r['found']);
});

/// Look for them all again: Find it on the network for every device that
/// is not answering, then which came back.
Future<void> lookForThemAll(WidgetRef ref) async {
  final container = containerOf(ref);
  showMessage('Looking for every device that is not answering');
  final r = await container.read(homeViewProvider).findAll();
  if (r['ok'] != true) {
    showMessage(errorMessage(r));
    return;
  }
  showMessage('${r['message']}');
  await container.read(devicesProvider.notifier).refresh();
}

/// "Movie time ran" with Undo, which puts back each device the scene
/// changed to how it was just before (Decision 9).
void sceneRanWithUndo(
  ProviderContainer container,
  String id,
  String text, {
  bool canUndo = true,
}) {
  // A run that changed nothing has nothing to put back.
  if (!canUndo) {
    showMessage(text);
    return;
  }
  // Read now: the screen that ran it may be gone by the time Undo is tapped.
  final calls = container.read(homeViewProvider);
  final devices = container.read(devicesProvider.notifier);
  showMessage(
    text,
    action: 'Undo',
    onAction: () async {
      final r = await calls.undoScene(id);
      showMessage(r['ok'] == true ? '${r['message']}' : errorMessage(r));
      await devices.refresh();
    },
  );
}
