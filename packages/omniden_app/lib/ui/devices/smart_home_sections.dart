import 'dart:async';

import 'package:flutter/material.dart';
import 'package:omniden_engine/omniden_engine.dart' show presenceDriverId;

import '../../api/engine_calls.dart' show DeviceView;
import '../../api/smart_home_calls.dart';
import '../../service/ble_beacon.dart';
import '../design/design.dart';
import '../home/energy_card.dart';
import 'weather_page.dart';

/// What the home helpers add in front on a device page: today's energy on
/// a plug that reports power, the weather page on the weather thing, and the
/// walk-up BLE Auto-Home toggle on an `omniden_presence` node.
/// "Follow the sun" on a light sits in its More settings.
class DeviceSmartSections extends StatelessWidget {
  const DeviceSmartSections({super.key, required this.device});

  final DeviceView device;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (device.driver == presenceDriverId) const _PresenceBeaconSection(),
      if (reportsEnergy(device)) EnergySection(device: device),
      if (device.driver == SmartHomeCalls.weatherDriver)
        OmniListRow(
          key: ValueKey('open-weather-${device.id}'),
          icon: OmniIcons.sun,
          title: 'The weather',
          subtitle: WeatherView(device.state).line,
          chevron: true,
          onTap: () => openWeather(context, device.id),
        ),
    ],
  );
}

class _PresenceBeaconSection extends StatefulWidget {
  const _PresenceBeaconSection();

  @override
  State<_PresenceBeaconSection> createState() => _PresenceBeaconSectionState();
}

class _PresenceBeaconSectionState extends State<_PresenceBeaconSection> {
  final _beacon = const BleBeacon();
  BleBeaconStatus? _status;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final s = await _beacon.status();
    if (mounted) setState(() => _status = s);
  }

  Future<void> _toggle(bool value) async {
    final s = await _beacon.setEnabled(value);
    if (mounted) setState(() => _status = s);
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (status == null) return const SizedBox.shrink();
    final String subtitle;
    if (!status.supported) {
      subtitle = 'BLE advertising is not supported on this phone';
    } else if (!status.enabled) {
      subtitle = 'Off · Wi-Fi Auto-Home still works when you join home Wi-Fi';
    } else if (!status.allowed) {
      subtitle = 'Tap to allow Nearby devices permission for BLE Auto-Home';
    } else if (!status.bluetoothOn) {
      subtitle = 'Turn on Bluetooth to advertise walk-up Auto-Home beacon';
    } else if (status.advertising) {
      subtitle = 'Active · disarms automatically as you walk up';
    } else {
      subtitle = 'Starting BLE proximity beacon...';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const OmniSectionHeader('Walk-up Auto-Home'),
        SwitchListTile.adaptive(
          key: const ValueKey('presence-ble-beacon-switch'),
          secondary: const Icon(OmniIcons.bluetooth),
          title: const Text('BLE proximity beacon'),
          subtitle: Text(subtitle),
          value: status.enabled && status.allowed,
          onChanged: status.supported ? _toggle : null,
        ),
      ],
    );
  }
}
