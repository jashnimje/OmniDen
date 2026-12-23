import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/engine_calls.dart';
import '../../api/removed_calls.dart';
import '../../state/house_providers.dart' show houseAlertsProvider;
import '../../state/providers.dart';
import '../design/design.dart';

/// How long the house waits before a device counts as not answering, as
/// the engine's alerts have it.
const houseAlertMinutes = 10;

/// The waits a device can choose instead of the house's.
const alertMinuteChoices = [5, 10, 30, 60, 120];

/// One device's own alert choice: whether it tells when it stops
/// answering ([offline], null for the house's) and after how many minutes
/// ([minutes], null for the house's).
typedef AlertChoice = ({bool? offline, int? minutes});

/// "10 minutes", "1 hour", "2 hours".
String alertWait(int minutes) => switch (minutes) {
  60 => '1 hour',
  final m when m % 60 == 0 => '${m ~/ 60} hours',
  1 => '1 minute',
  final m => '$m minutes',
};

/// What the More settings row says: "Same as the house, after 10
/// minutes" until someone changes it.
String alertChoiceWords(AlertChoice c, {required bool houseOn}) {
  if (c.offline == false) return 'Don\'t tell me. It leaves the counts';
  final wait = alertWait(c.minutes ?? houseAlertMinutes);
  if (c.offline == true) return 'Tell me after $wait';
  if (!houseOn) return 'Same as the house, which does not tell';
  return 'Same as the house, after $wait';
}

/// "Tell me when it stops answering" in a device's More settings: the
/// house's choice until changed here, then this device's own. A device
/// set not to tell still reads "Not answering", and leaves the bell, Needs
/// a look and Home's not answering row.
class DeviceAlertRow extends ConsumerWidget {
  const DeviceAlertRow({super.key, required this.device});

  final DeviceView device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = device;
    final houseOn = ref.watch(houseAlertsProvider).value?.offline ?? false;
    final choice = (offline: d.alertsOffline, minutes: d.alertsMinutes);
    return OmniListRow(
      key: ValueKey('device-alerts-${d.id}'),
      icon: OmniIcons.notifications,
      title: 'Tell me when it stops answering',
      subtitle: alertChoiceWords(choice, houseOn: houseOn),
      chevron: true,
      onTap: () => _pick(context, ref, choice, houseOn),
    );
  }

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    AlertChoice now,
    bool houseOn,
  ) async {
    final d = device;
    final container = containerOf(ref);
    final picked = await showPickerSheet<AlertChoice>(
      context,
      title: 'Tell me when ${d.name} stops answering',
      subtitle: 'For this device only. The house\'s choice is in Settings.',
      selected: now,
      sections: [
        PickerSection([
          PickerItem(
            key: ValueKey('alert-house-${d.id}'),
            value: (offline: null, minutes: null),
            title: 'Same as the house',
            subtitle: houseOn
                ? 'Tell me after ${alertWait(houseAlertMinutes)}'
                : 'The house does not tell',
          ),
        ]),
        PickerSection(title: 'Tell me', [
          for (final m in alertMinuteChoices)
            PickerItem(
              key: ValueKey('alert-after-$m-${d.id}'),
              value: (offline: true, minutes: m),
              title: 'After ${alertWait(m)}',
            ),
        ]),
        PickerSection(title: 'Stay quiet', [
          PickerItem(
            key: ValueKey('alert-quiet-${d.id}'),
            value: (offline: false, minutes: null),
            title: 'Don\'t tell me',
            subtitle:
                'For a lamp on a wall switch. It still reads Not '
                'answering, and leaves the counts.',
          ),
        ]),
      ],
    );
    if (picked == null || picked == now) return;
    final r = await callEngineIn(container, RemovedCalls.alertsDevice, {
      'id': d.id,
      'offline': picked.offline,
      'minutes': picked.minutes,
    });
    if (r['ok'] == true) {
      await container.read(devicesProvider.notifier).refresh();
    }
  }
}
