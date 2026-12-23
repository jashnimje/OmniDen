import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/engine_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import '../devices/device_sections.dart' show roomPresets;
import '../home/home_data.dart' show roomsProvider;

const _noRoom = '';

/// The room picker of the add flow and the board and tag pages: the rooms
/// from `room.list`, "No room", and "New room", which makes one with
/// `room.save`. [value] and [onChanged] carry the room id, '' for none.
class RoomField extends ConsumerStatefulWidget {
  const RoomField({super.key, required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  ConsumerState<RoomField> createState() => _RoomFieldState();
}

class _RoomFieldState extends ConsumerState<RoomField> {
  List<Room>? _rooms;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final rooms = await EngineApi(ref.read(engineClientProvider)).rooms();
    if (mounted) setState(() => _rooms = rooms.or(const []));
  }

  Future<void> _create() async {
    final name = await showPromptSheet(
      context,
      title: 'New room',
      label: 'Room name',
      action: 'Add',
      suggestions: [
        for (final r in roomPresets)
          if (!(_rooms ?? const []).any((x) => x.name == r)) r,
      ],
    );
    if (name == null || !mounted) return;
    final container = containerOf(ref);
    final saved = await container
        .read(engineApiProvider)
        .saveRoom(name: name.trim());
    if (saved.value case final id?) {
      container.invalidate(roomsProvider);
      if (!mounted) return;
      await _load();
      if (mounted) widget.onChanged(id);
    }
  }

  Future<void> _pick(List<Room> rooms, String value) async {
    var add = false;
    final picked = await showPickerSheet<String>(
      context,
      title: 'Room',
      selected: value,
      sections: [
        PickerSection([
          const PickerItem(
            value: _noRoom,
            title: 'No room',
            icon: OmniIcons.remove,
          ),
          for (final r in rooms)
            PickerItem(value: r.id, title: r.name, icon: OmniIcons.room),
        ]),
      ],
      addLabel: 'New room',
      onAdd: () => add = true,
    );
    if (!mounted) return;
    if (add) {
      await _create();
    } else if (picked != null) {
      widget.onChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rooms = _rooms ?? const <Room>[];
    final room = rooms.where((r) => r.id == widget.value).firstOrNull;
    return OmniFormRow(
      key: const ValueKey('room-field'),
      label: 'Room',
      value: room?.name ?? 'No room',
      onTap: () => _pick(rooms, room?.id ?? _noRoom),
    );
  }
}

/// Renames a device and moves it to a room, through `device.organize`.
Future<void> showOrganizeSheet(BuildContext context, Json device) =>
    SheetTemplate.show<void>(
      context,
      builder: (_) => _OrganizeSheet(device: device),
    );

class _OrganizeSheet extends ConsumerStatefulWidget {
  const _OrganizeSheet({required this.device});

  final Json device;

  @override
  ConsumerState<_OrganizeSheet> createState() => _OrganizeSheetState();
}

class _OrganizeSheetState extends ConsumerState<_OrganizeSheet> {
  late final _name = TextEditingController(
    text: '${widget.device['name'] ?? ''}',
  );
  late var _room = DeviceView(widget.device).roomId ?? '';
  var _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final devices = ref.read(devicesProvider.notifier);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    final reply = await ref
        .read(engineApiProvider)
        .organizeDevice(
          '${widget.device['id']}',
          name: _name.text.trim(),
          room: _room,
        );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!reply.ok) return;
    await devices.refresh();
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) => SheetTemplate(
    title: 'Name and room',
    primaryLabel: 'Save',
    primaryKey: const ValueKey('organize-save'),
    onPrimary: _saving || _name.text.trim().isEmpty ? null : _save,
    missing: 'Give it a name first.',
    children: (context) => [
      OmniTextField(
        label: 'Name',
        fieldKey: const ValueKey('organize-name'),
        controller: _name,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
      ),
      OmniBlock.field(
        child: RoomField(
          value: _room,
          onChanged: (r) => setState(() => _room = r),
        ),
      ),
    ],
  );
}
