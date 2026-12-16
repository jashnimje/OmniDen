import 'package:flutter/foundation.dart' show mergeSort;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/engine_calls.dart';
import '../../state/providers.dart';
import '../add/guided_steps_page.dart' show openSetup;
import '../design/design.dart';
import '../home/tile_look.dart' show tileTint;
import 'capability_control.dart'
    show CapabilityControl, foldedKey, remoteKeysOf;
import 'device_controls.dart';
import 'device_sections.dart';
import 'device_text.dart';
import 'light_panels.dart' show modeOf, sceneChoicesOf;
import 'open_device.dart' show DeviceGone;
import 'smart_home_sections.dart';

/// 3.2: one layout for every simple device. A hero with its main state and
/// the power button and the controls its capabilities need in front. Under
/// them, collapsed, the automations that use it, what happened to it, and
/// its room, settings and Remove. A device that stopped answering shows
/// 8.3's help instead of controls.
class DevicePage extends ConsumerWidget {
  const DevicePage({super.key, required this.id});

  final String id;

  /// Whether [d] is a phone. Its first toggle is the torch, so its hero
  /// shows the screen and battery rather than a power button.
  static bool _isPhone(DeviceView d) => kindOf(d) == DeviceKind.phone;

  /// The capabilities the hero and the sliders already cover.
  static bool _shownAbove(DeviceView d, Json cap) => switch (cap['type']) {
    'toggle' => !_isPhone(d) && cap['id'] == d.capabilityOf('toggle')?['id'],
    'level' || 'color_temp' || 'color_rgb' => true,
    _ => sceneChoicesOf(cap).isNotEmpty,
  };

  /// What a remote on the page already covers: an action named for one
  /// of its keys (Home, Volume up, Mute), and the id beside a reading
  /// ("Id of the app on screen" beside "App on screen"). An id is not
  /// for a person, and a second Home button says nothing new.
  static bool _covered(DeviceView d, Json cap) {
    final keys = {
      for (final c in d.capabilities)
        for (final k in remoteKeysOf(c)) foldedKey(k),
    };
    final id = '${cap['id']}';
    if (keys.isNotEmpty &&
        (cap['type'] == 'action' || cap['type'] == 'exec') &&
        keys.contains(foldedKey(id))) {
      return true;
    }
    if (cap['type'] == 'sensor' && id.endsWith('_id')) {
      final named = id.substring(0, id.length - 3);
      return d.capabilities.any(
        (c) => c['type'] == 'sensor' && c['id'] == named,
      );
    }
    return false;
  }

  /// Whether [cap] draws as a list row (a switch, an action, an event or
  /// a reading) rather than a control of its own.
  static bool _isRow(Json cap) => const {
    'toggle',
    'action',
    'exec',
    'event',
    'sensor',
  }.contains(cap['type']);

  static int _rank(Json cap) => switch (cap['type']) {
    'toggle' => 0,
    'event' => 2,
    _ => 1,
  };

  /// [caps] as Controls (switches and the rest), Actions and Events.
  static List<(String, List<Json>)> _groups(List<Json> caps) => [
    (
      'Controls',
      [
        for (final c in caps)
          if (!{'action', 'exec', 'event'}.contains(c['type'])) c,
      ],
    ),
    (
      'Actions',
      [
        for (final c in caps)
          if (c['type'] == 'action' || c['type'] == 'exec') c,
      ],
    ),
    (
      'Events',
      [
        for (final c in caps)
          if (c['type'] == 'event') c,
      ],
    ),
  ];

  static String _heroTitle(DeviceView d) {
    if (_isPhone(d)) {
      return switch (d.state['screen_on']) {
        true => 'Screen on',
        false => 'Screen off',
        _ => 'Screen not read yet',
      };
    }
    if (!d.hasPower) return stateLine(d);
    final on = powerOf(d);
    if (on == null) return 'Not read yet';
    if (!on) return 'Off';
    final level = brightnessOf(d);
    final v = level == null ? null : d.state[level['stateKey']];
    return v is num ? 'On · ${levelText(level!, v)}' : 'On';
  }

  static String? _phoneSubtitle(DeviceView d) {
    final battery = d.state['battery'];
    final parts = [
      if (battery is num)
        'Battery ${formatValue(battery, '%')}'
            '${d.state['charging'] == true ? ', charging' : ''}',
      if (d.room != null) d.room!,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  static String? _heroSubtitle(DeviceView d) {
    if (_isPhone(d)) return _phoneSubtitle(d);
    // The scene, colour or white the engine says it is in.
    if (modeOf(d)?['label'] case final String mode when powerOf(d) == true) {
      return [mode, ?d.room].join(' · ');
    }
    final k = kelvinNow(d);
    final parts = [
      if (k != null && powerOf(d) == true)
        switch (warmthWord(k)) {
          'warm' => 'Warm white',
          'cool' => 'Cool white',
          _ => 'Neutral white',
        },
      // A device with power and no white of its own says its main reading
      // ("What is playing: Evening news"), so the hero says more than On.
      if (k == null && d.hasPower) ?_mainReading(d),
      if (d.room != null) d.room!,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// The first reading the device reports, in words.
  static String? _mainReading(DeviceView d) {
    for (final c in d.capabilities) {
      if (c['type'] != 'sensor') continue;
      final v = d.state[c['stateKey']];
      if (v == null || '$v'.isEmpty) continue;
      final unit = rangeOf(c).unit;
      final value = switch (v) {
        final bool b => b ? 'on' : 'off',
        final num n => formatValue(n, unit),
        _ => '$v',
      };
      return '${c['label']}: $value';
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = liveDevice(ref, id);
    if (d == null) {
      return DeviceGone(loading: ref.watch(devicesProvider).isLoading);
    }
    ref.listen(
      devicesProvider.select(
        (v) => v.value?.where((j) => j['id'] == id).firstOrNull?['state'],
      ),
      (_, _) => ref.invalidate(deviceHistoryProvider(id)),
    );
    final phone = _isPhone(d);
    final others = [
      for (final c in d.capabilities)
        if (!_shownAbove(d, c) &&
            !_covered(d, c) &&
            !(phone && c['type'] == 'sensor'))
          c,
    ];
    // A phone has many events and actions: its switches (the torch, Do
    // Not Disturb) go first so they are not buried under the events.
    if (phone) mergeSort(others, compare: (a, b) => _rank(a) - _rank(b));
    final readings = [
      if (phone)
        for (final c in d.capabilities)
          if (c['type'] == 'sensor') c,
    ];
    final lit = phone ? d.state['screen_on'] == true : shownOn(ref, d);
    final sections = deviceSections(ref, d);
    return DetailPage(
      key: ValueKey('device-page-$id'),
      title: d.name,
      actions: [
        FavouriteStar(device: d),
        DeviceMenu(device: d, onRemove: () => removeDevice(context, ref, d)),
      ],
      banners: [
        // What the engine says the device refuses commands without (a
        // WiZ bulb's home key), with the setup step that asks for it.
        if (d.json['problem'] case {'message': final String message})
          OmniBanner.warning(
            message,
            key: ValueKey('device-problem-$id'),
            actionLabel: 'Add it',
            onAction: () => openSetup(context, d.json),
          ),
        // A control that runs a command on the device asks before each
        // run (CapabilityControl), so it needs no banner here.
      ],
      hero: d.online
          ? OmniHeroCard(
              key: ValueKey('device-hero-$id'),
              title: _heroTitle(d),
              subtitle: _heroSubtitle(d),
              tone: lit ? HeroTone.accent : HeroTone.plain,
              // A light's own colour, as on its tile.
              tint: phone ? null : tileTint(d),
              trailing: d.hasPower && !phone
                  ? OmniPowerButton(
                      key: ValueKey('device-power-$id'),
                      on: lit,
                      label: '${d.name} power',
                      onPressed: () => togglePower(ref, d),
                    )
                  : null,
            )
          // Not answering still shows where the control lives: the power
          // button greyed out beside why it cannot be used.
          : offlineProblem(
              context,
              ref,
              d,
              trailing: d.hasPower && !phone
                  ? OmniPowerButton(
                      key: ValueKey('device-power-$id'),
                      on: false,
                      label: '${d.name} power, not answering',
                      onPressed: null,
                    )
                  : null,
            ),
      children: (context) => [
        if (d.online) ...[
          LightControls(device: d, modes: true),
          // Grouped by what each does, so a device with many (the phone)
          // reads as sections rather than one long stack.
          for (final (title, group) in _groups(others))
            if (group.isNotEmpty)
              OmniSection(
                title: title,
                children: [
                  if (title == 'Events')
                    Text(
                      'Things it does. Each can start an automation.',
                      style: OmniText.captionOf(context),
                    ),
                  // Controls that are not rows (a remote, a slider, a typed
                  // command) first, then the rows as one run, divided
                  // between rows and not after the last.
                  for (final c in group)
                    if (!_isRow(c))
                      CapabilityControl(device: d.json, capability: c),
                  if (group.any(_isRow))
                    OmniListGroup.collection(
                      children: [
                        for (final c in group)
                          if (_isRow(c))
                            CapabilityControl(device: d.json, capability: c),
                      ],
                    ),
                ],
              ),
          if (readings.isNotEmpty)
            OmniSection(
              title: 'Readings',
              children: [
                OmniListGroup.collection(
                  children: [
                    for (final c in readings)
                      CapabilityControl(device: d.json, capability: c),
                  ],
                ),
              ],
            ),
          DeviceSmartSections(device: d),
        ],
      ],
      sections: (_) => sections,
    );
  }
}
