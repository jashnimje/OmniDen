import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/engine_calls.dart';
import '../../api/house_calls.dart';
import '../../state/house_providers.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import '../devices/device_text.dart';
import 'home_screen.dart' show RoomDevicesPage, TileGrid;
import 'home_data.dart' show driversProvider;
import 'tile_look.dart' show hasMainPower;

/// What a room holds, by kind, in a few words for its tile: "Light on ·
/// plug off · 1 not answering". A room of lights alone reads as before,
/// "All on, 90%". [devices] are the room's devices, lights included, and
/// [drivers] gives each its kind. The lights' counts come from [room],
/// as the engine reads them.
String roomTileSummary(
  RoomLights room,
  List<DeviceView> devices,
  Map<String, Json> drivers,
) {
  final groups = <(String, String), List<DeviceView>>{};
  for (final d in devices) {
    final category = drivers[d.driver]?['category'] ?? d.json['category'];
    if (category == 'lighting') continue;
    final noun = switch (kindOf(d)) {
      DeviceKind.tv => ('TV', 'TVs'),
      DeviceKind.sensor => ('sensor', 'sensors'),
      DeviceKind.board => ('board', 'boards'),
      DeviceKind.tag => ('tag', 'tags'),
      DeviceKind.person || DeviceKind.place || DeviceKind.phone => null,
      DeviceKind.simple => switch (category) {
        'power' => ('plug', 'plugs'),
        'media' => ('speaker', 'speakers'),
        'computer' => ('computer', 'computers'),
        _ => ('device', 'devices'),
      },
    };
    if (noun == null) continue;
    groups.putIfAbsent(noun, () => []).add(d);
  }
  if (groups.isEmpty) return room.summary;
  final parts = <String>[];
  var offline = room.offline;
  final lights = room.lights - room.offline;
  if (lights == 1) {
    parts.add(
      room.anyOn
          ? 'light on${room.brightness == null ? '' : ' at ${room.brightness}%'}'
          : 'light off',
    );
  } else if (lights > 1) {
    parts.add(_countWords(room.lightsOn, lights, 'light', 'lights'));
  }
  for (final MapEntry(key: (one, many), value: list) in groups.entries) {
    final answering = list.where(listedOnline).toList();
    offline += list.length - answering.length;
    if (answering.isEmpty) continue;
    final switches = answering.where(hasMainPower).toList();
    if (switches.length == answering.length) {
      final on = switches.where(isLit).length;
      parts.add(
        answering.length == 1
            ? '$one ${on == 1 ? 'on' : 'off'}'
            : _countWords(on, answering.length, one, many),
      );
    } else {
      parts.add(answering.length == 1 ? '1 $one' : '${answering.length} $many');
    }
  }
  if (parts.isEmpty) return 'None answering';
  if (offline > 0) parts.add('$offline not answering');
  final line = parts.join(' · ');
  return line[0].toUpperCase() + line.substring(1);
}

/// "2 lights on", "1 of 3 plugs on", "lights off".
String _countWords(int on, int of, String one, String many) => on == 0
    ? '$many off'
    : on == of
    ? '$on $many on'
    : '$on of $of $many on';

/// One tile per room with lights, on Home's grid with the device tiles:
/// a tap opens the room, the icon turns every light in it on or off, and
/// a long press sets one brightness for them all.
class RoomTileRow extends ConsumerWidget {
  const RoomTileRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rooms = ref.watch(roomLightsProvider).value ?? const <RoomLights>[];
    if (rooms.isEmpty) return const SizedBox.shrink();
    return OmniSection(
      title: 'Rooms',
      children: [
        OmniTileGrid(
          key: const ValueKey('room-tiles'),
          columns: TileGrid.columnsOf(context),
          children: [for (final room in rooms) RoomTile(room: room)],
        ),
      ],
    );
  }
}

class RoomTile extends ConsumerWidget {
  const RoomTile({super.key, required this.room});

  final RoomLights room;

  Future<void> _send(WidgetRef ref, String capability, Json params) async {
    final container = containerOf(ref);
    final r = await ref
        .read(houseApiProvider)
        .roomLights(room.id, capability, params);
    if (r['ok'] != true) {
      showMessage(errorMessage(r));
    } else if (r['results'] case final List results
        when results.any((e) => e is Map && e['ok'] != true)) {
      showMessage('Some lights in ${room.name} did not answer');
    }
    await container.read(roomLightsProvider.notifier).refresh();
  }

  void _open(BuildContext context, WidgetRef ref) {
    final ids = [
      for (final d in ref.read(devicesProvider).value ?? const <Json>[])
        if (d['roomId'] == room.id) '${d['id']}',
    ];
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RoomDevicesPage(title: room.name, ids: ids),
      ),
    );
  }

  List<DeviceView> _devices(WidgetRef ref) => [
    for (final d in ref.watch(devicesProvider).value ?? const <Json>[])
      if (d['roomId'] == room.id) DeviceView(d),
  ];

  Map<String, Json> _drivers(WidgetRef ref) =>
      ref.watch(driversProvider).value ?? const {};

  /// No light in the room answers, so the tile is the muted offline tile.
  bool get _offline => room.lights > 0 && room.offline >= room.lights;

  @override
  Widget build(BuildContext context, WidgetRef ref) => OmniTile(
    key: ValueKey('room-tile-${room.id}'),
    icon: OmniIcons.light,
    offline: _offline,
    name: room.name,
    state: roomTileSummary(room, _devices(ref), _drivers(ref)),
    on: room.anyOn,
    tapHint: 'Opens the room',
    onTap: () => _open(context, ref),
    iconKey: ValueKey('room-power-${room.id}'),
    iconLabel: _offline
        ? null
        : room.anyOn
        ? 'Turn the lights in ${room.name} off'
        : 'Turn the lights in ${room.name} on',
    onIconTap: _offline
        ? null
        : () => _send(ref, 'power', {'value': !room.anyOn}),
    onLongPress: _offline ? null : () => _brightness(context, ref),
  );

  Future<void> _brightness(BuildContext context, WidgetRef ref) =>
      SheetTemplate.show<void>(
        context,
        builder: (context) => SheetTemplate(
          title: '${room.name} lights',
          subtitle: 'One brightness for every light in the room.',
          children: (context) => [
            OmniLabelledSlider(
              key: ValueKey('room-brightness-${room.id}'),
              label: 'Brightness',
              value: (room.brightness ?? 100).toDouble(),
              min: 1,
              max: 100,
              step: 1,
              format: (v) => '${v.round()}%',
              onChangeEnd: (v) =>
                  _send(ref, 'brightness', {'value': v.round()}),
            ),
          ],
        ),
      );
}
