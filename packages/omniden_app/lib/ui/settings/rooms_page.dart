import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/engine_calls.dart';
import '../../state/providers.dart';
import '../../state/removal.dart';
import '../design/design.dart';
import '../devices/device_sections.dart' show askRoomName;
import '../home/home_data.dart';

/// The rooms in their order: add, rename, drag to reorder, remove. Home
/// and Devices show rooms in this order.
class RoomsPage extends ConsumerWidget {
  const RoomsPage({super.key});

  /// Takes the [container]: each caller has awaited the engine first, and
  /// the page may be gone.
  Future<void> _reload(ProviderContainer container) async {
    container.invalidate(roomsProvider);
    await container.read(devicesProvider.notifier).refresh();
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final container = containerOf(ref);
    final name = await askRoomName(context);
    if (name == null) return;
    final saved = await container.read(engineApiProvider).saveRoom(name: name);
    if (saved.ok) await _reload(container);
  }

  Future<void> _rename(BuildContext context, WidgetRef ref, Room r) async {
    final container = containerOf(ref);
    final name = await askRoomName(context, initial: r.name);
    if (name == null || name == r.name) return;
    final saved = await container
        .read(engineApiProvider)
        .saveRoom(id: r.id, name: name, order: r.order);
    if (saved.ok) await _reload(container);
  }

  /// Removes [r] at once. Its devices stay, in no room, and Undo puts the
  /// room back with them.
  Future<void> _remove(BuildContext context, WidgetRef ref, Room r) async {
    final devices = ref.read(devicesProvider.notifier);
    final rooms = ProviderScope.containerOf(context, listen: false);
    await removeWithUndo(
      ref,
      command: EngineCalls.roomRemove,
      args: {'id': r.id},
      what: r.name,
      after: () async {
        rooms.invalidate(roomsProvider);
        await devices.refresh();
      },
    );
  }

  Future<void> _reorder(
    WidgetRef ref,
    List<Room> rooms,
    int from,
    int to,
  ) async {
    final container = containerOf(ref);
    final ids = [for (final r in rooms) r.id];
    final moved = ids.removeAt(from);
    ids.insert(to, moved);
    final done = await container.read(engineApiProvider).orderRooms(ids);
    if (done.ok) await _reload(container);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rooms = ref.watch(roomsProvider);
    final list = rooms.value ?? const <Room>[];
    return ListPage.custom(
      title: 'Rooms',
      actions: [
        OmniIconAction(
          key: const ValueKey('rooms-add'),
          icon: OmniIcons.add,
          label: 'Add a room',
          onPressed: () => _add(context, ref),
        ),
      ],
      state: OmniLoad.of(
        rooms,
        isEmpty: (r) => r.isEmpty,
        error: 'The rooms did not load.',
        onRetry: () => ref.invalidate(roomsProvider),
      ),
      empty: const OmniEmptyState(
        key: ValueKey('rooms-empty'),
        icon: OmniIcons.room,
        title: 'No rooms yet',
        message:
            'Rooms group your devices on Home and in Devices. Tap the plus '
            'at the top to add one.',
      ),
      body: (context, padding) => ReorderableListView(
        key: const ValueKey('rooms-list'),
        padding: padding,
        buildDefaultDragHandles: false,
        onReorderItem: (from, to) => _reorder(ref, list, from, to),
        children: [
          for (var i = 0; i < list.length; i++)
            // A room's icon box, as every other row has, so the names
            // share their edge; the drag handle closes the row.
            OmniListRow(
              key: ValueKey('room-${list[i].id}'),
              icon: OmniIcons.room,
              title: list[i].name,
              subtitle:
                  '${list[i].deviceCount} device${list[i].deviceCount == 1 ? '' : 's'}',
              divider: i < list.length - 1,
              onTap: () => _rename(context, ref, list[i]),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OmniIconAction(
                    key: ValueKey('room-remove-${list[i].id}'),
                    icon: OmniIcons.delete,
                    label: 'Remove ${list[i].name}',
                    onPressed: () => _remove(context, ref, list[i]),
                  ),
                  ReorderableDragStartListener(
                    index: i,
                    child: SizedBox.square(
                      dimension: OmniTarget.min,
                      child: Icon(
                        OmniIcons.drag,
                        color: OmniPalette.of(context).muted,
                        semanticLabel: 'Drag to reorder',
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
