import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/engine_calls.dart';
import '../../api/tv_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import '../add/pair_sheet.dart' show showPairDevice;
import '../devices/device_controls.dart';
import '../devices/device_sections.dart'
    show pickRoom, removeDevice, retryDevice;
import '../devices/device_text.dart';
import '../devices/open_device.dart';
import 'home_data.dart';
import 'tile_look.dart' show hasMainPower;

/// 1.2: a long press on a tile or a Devices row. The device's name,
/// driver and room, its power switch, the controls its capabilities need,
/// then favourite, room, rename and remove (each also on its page), and
/// "Open device". [context] is the tab's, so the device page opens inside
/// the tab.
Future<void> showQuickSheet(BuildContext context, String id) =>
    showOmniSheet<void>(
      context,
      builder: (_) => QuickSheet(id: id, onOpen: () => openDevice(context, id)),
    );

class QuickSheet extends ConsumerWidget {
  const QuickSheet({super.key, required this.id, required this.onOpen});

  final String id;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final json = ref
        .watch(devicesProvider)
        .value
        ?.where((d) => d['id'] == id)
        .firstOrNull;
    if (json == null) {
      return SheetTemplate(
        title: 'Not here any more',
        state: const OmniLoad.empty(),
        empty: const OmniEmptyState(
          icon: OmniIcons.info,
          title: 'This device was removed.',
          compact: true,
        ),
        children: (_) => const [],
      );
    }
    final d = DeviceView(json);
    final drivers = ref.watch(driversProvider).value ?? const {};
    final tv = kindOf(d) == DeviceKind.tv;
    final unpaired = tvNeedsPairing(d);
    final playing = tv ? TvState.ofDevice(json) : null;
    return SheetTemplate(
      key: ValueKey('quick-sheet-$id'),
      title: d.name,
      subtitle: tv
          ? tvLine(d)
          : [
              shortDriverName(drivers[d.driver], d.driver),
              ?d.room,
            ].where((s) => s.isNotEmpty).join(' · '),
      trailing: hasMainPower(d) && !unpaired ? PowerSwitch(device: d) : null,
      children: (context) => [
        if (!d.online && !tv)
          OmniProblem(
            key: ValueKey('quick-offline-$id'),
            title: 'Not answering',
            cause: 'It may be switched off at the wall, or on another Wi-Fi',
            actionKey: ValueKey('quick-retry-$id'),
            actionLabel: 'Try again',
            busyLabel: 'Asking it',
            onAction: () => retryDevice(ref, d),
          )
        else if (unpaired) ...[
          Text(
            'Pair it to use its remote here. Keep the TV on, then type the '
            'code it shows.',
            style: OmniText.body,
          ),
          const SizedBox(height: OmniSpace.md),
          OmniButton(
            key: ValueKey('quick-pair-$id'),
            label: 'Pair',
            onPressed: () => showPairDevice(context, json),
          ),
        ] else if (tv) ...[
          if (playing?.app != null)
            Padding(
              padding: const EdgeInsets.only(bottom: OmniSpace.sm),
              child: Text(
                [
                  appName(playing!.app!),
                  if (playing.playing case final String p) p,
                ].join(' · '),
                key: ValueKey('tv-card-now-$id'),
                style: OmniText.captionOf(context),
              ),
            ),
          TvQuickControls(device: d),
        ] else
          LightControls(device: d),
        const SizedBox(height: OmniSpace.md),
        _organize(context, ref, d),
        const SizedBox(height: OmniSpace.md),
        OmniButton.ghost(
          key: ValueKey('quick-open-$id'),
          label: 'Open device',
          onPressed: () {
            Navigator.of(context).pop();
            onOpen();
          },
        ),
      ],
    );
  }

  /// The same favourite, room, rename and remove its page offers.
  Widget _organize(BuildContext context, WidgetRef ref, DeviceView d) {
    Future<void> organize({bool? favourite, String? name}) async {
      final container = containerOf(ref);
      final done = await ref
          .read(engineApiProvider)
          .organizeDevice(d.id, favourite: favourite, name: name);
      if (done.ok) await container.read(devicesProvider.notifier).refresh();
    }

    return OmniListGroup(
      key: ValueKey('quick-organize-$id'),
      children: [
        OmniListRow(
          key: ValueKey('quick-favourite-$id'),
          icon: OmniIcons.star,
          title: d.favourite ? 'Remove from favourites' : 'Add to favourites',
          onTap: () => organize(favourite: !d.favourite),
        ),
        OmniListRow(
          key: ValueKey('quick-room-$id'),
          icon: OmniIcons.room,
          title: 'Room',
          subtitle: d.room ?? 'Not in a room',
          chevron: true,
          onTap: () => pickRoom(context, ref, d),
        ),
        OmniListRow(
          key: ValueKey('quick-rename-$id'),
          icon: OmniIcons.edit,
          title: 'Rename',
          chevron: true,
          onTap: () async {
            final name = await showPromptSheet(
              context,
              title: 'Rename ${d.name}',
              label: 'Name',
              initial: d.name,
            );
            if (name != null && name != d.name) await organize(name: name);
          },
        ),
        OmniListRow(
          key: ValueKey('quick-remove-$id'),
          icon: OmniIcons.delete,
          title: 'Remove',
          subtitle: 'Its history goes too, so it asks first',
          divider: false,
          onTap: () => removeDevice(context, ref, d),
        ),
      ],
    );
  }
}
