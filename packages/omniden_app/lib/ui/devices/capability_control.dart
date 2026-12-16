import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/providers.dart';

import 'package:material_symbols_icons/symbols.dart';

import '../automations/form_parts.dart'
    show ChoiceSheet, ParamChoice, ParamControls;
import '../automations/pickers.dart' show phoneAppChoices;
import '../design/design.dart';
import 'light_panels.dart' show ColourSwatches;

/// The controls of the capabilities the device page has no special layout
/// for (actions with params, text commands, remotes, sensors, events),
/// chosen by capability type, and the params form the rule builder reuses.
/// Nothing here knows about a specific device.

/// True for a device that runs commands on a host, where a tap can do harm.
bool isHighRiskCapability(Json cap) =>
    cap['highRisk'] == true || cap['type'] == 'exec';

/// One control for one capability, chosen by capability type.
class CapabilityControl extends ConsumerStatefulWidget {
  const CapabilityControl({
    super.key,
    required this.device,
    required this.capability,
  });

  final Json device;
  final Json capability;

  @override
  ConsumerState<CapabilityControl> createState() => _CapabilityControlState();
}

class _CapabilityControlState extends ConsumerState<CapabilityControl> {
  double? _dragging;

  /// What a switch the device does not report was last set to here.
  bool? _sent;
  Json get cap => widget.capability;
  String get deviceId => widget.device['id'] as String;
  String get id => cap['id'] as String;
  Json get state =>
      Map<String, Object?>.from(widget.device['state'] as Map? ?? const {});
  Object? get current =>
      cap['stateKey'] == null ? null : state[cap['stateKey']];
  Json get params =>
      Map<String, Object?>.from(cap['params'] as Map? ?? const {});
  Json get valueParam =>
      Map<String, Object?>.from(params['value'] as Map? ?? const {});

  /// Invokes the capability, after the user confirms when it runs on a host.
  Future<bool> _invoke(Json params) async {
    if (isHighRiskCapability(cap)) {
      final ok = await confirm(
        context,
        title: 'Run ${cap['label']}?',
        body:
            'This runs a command on ${widget.device['host']} '
            '(${widget.device['name']}).',
        action: 'Run',
      );
      if (!ok || !mounted) return false;
    }
    final result = await callEngine(ref, 'device.invoke', {
      'id': deviceId,
      'capability': id,
      'params': params,
    });
    return result['ok'] == true;
  }

  @override
  Widget build(BuildContext context) {
    final key = ValueKey('$deviceId.$id');
    final known = cap['stateKey'] != null && state.containsKey(cap['stateKey']);
    switch (cap['type']) {
      case 'toggle':
        // A switch when its state is known. One the device does not
        // report, or has not reported yet, gets Turn on and Turn off: a
        // switch would show off for a state nobody read. A phone's switches
        // are the same: Android tells no app whether the torch is on, so
        // the row says so rather than "Not read yet", which no read would
        // ever change, and then what was last set here.
        final name = '${cap['label']}';
        final readable =
            cap['stateKey'] != null && widget.device['driver'] != 'phone';
        Future<void> set(bool v) async {
          if (await _invoke({'value': v}) && mounted) {
            setState(() => _sent = v);
          }
        }

        if (known) {
          return OmniSwitchRow(
            key: key,
            icon: actionIconOf(cap),
            title: name,
            value: current == true,
            switchKey: ValueKey('switch-$deviceId.$id'),
            onChanged: set,
          );
        }
        return OmniListRow(
          key: key,
          icon: actionIconOf(cap),
          title: name,
          subtitle: !readable
              ? (_sent == null
                    ? 'It does not report whether it is on'
                    : 'Last set ${_sent! ? 'on' : 'off'} here')
              : 'Not read yet',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                key: ValueKey('turn-on-$deviceId.$id'),
                onPressed: () => set(true),
                child: const Text('Turn on'),
              ),
              TextButton(
                key: ValueKey('turn-off-$deviceId.$id'),
                onPressed: () => set(false),
                child: const Text('Turn off'),
              ),
            ],
          ),
        );
      case 'level' || 'color_temp':
        final min = (valueParam['min'] as num? ?? 0).toDouble();
        final max = (valueParam['max'] as num? ?? 100).toDouble();
        final unit = '${valueParam['unit'] ?? ''}';
        final shown =
            _dragging ?? (current is num ? (current! as num).toDouble() : null);
        final value = (shown ?? min).clamp(min, max);
        // Unread, it says so rather than showing the minimum as read.
        return OmniLabelledSlider(
          key: key,
          label: '${cap['label']}',
          min: min,
          max: max,
          step: 1,
          value: value,
          format: (v) =>
              shown == null && _dragging == null ? '-' : '${v.round()}$unit',
          onChanged: (v) => setState(() => _dragging = v),
          onChangeEnd: (v) async {
            await _invoke({'value': v.round()});
            if (mounted) setState(() => _dragging = null);
          },
        );
      case 'color_rgb':
        return ColourSwatches(key: key, onPick: _invoke);
      case 'action' || 'exec':
        final inputs = {
          for (final e in params.entries)
            e.key: Map<String, Object?>.from(e.value as Map),
        };
        final name = '${cap['label']}';
        if (inputs.isNotEmpty) {
          return OmniListRow(
            key: key,
            icon: actionIconOf(cap),
            title: name,
            chevron: true,
            onTap: () => SheetTemplate.show<void>(
              context,
              builder: (sheet) => SheetTemplate(
                title: name,
                children: (_) => [
                  ParamsForm(
                    label: name,
                    heading: false,
                    params: inputs,
                    choices: {
                      if (widget.device['driver'] == 'phone')
                        'package': phoneAppChoices,
                    },
                    onSubmit: (values) async {
                      final ok = await _invoke(values);
                      if (ok && sheet.mounted) Navigator.of(sheet).pop();
                      return ok;
                    },
                  ),
                ],
              ),
            ),
          );
        }
        return OmniListRow(
          key: key,
          icon: actionIconOf(cap),
          title: name,
          value: 'Run',
          semanticLabel: 'Run $name',
          onTap: () => _invoke(const {}),
        );
      case 'dpad_remote':
        return _Remote(
          key: key,
          keys: (valueParam['values'] as List? ?? const []).cast<String>(),
          deviceId: deviceId,
          capabilityId: id,
          send: (k) => _invoke({'value': k}),
        );
      // A command that takes one of a list of remote keys is a remote:
      // the D-pad and the keys used every time in front, the rest under
      // More buttons, never a box to type a key name into.
      case 'text_command' when remoteKeysOf(cap).isNotEmpty:
        return _Remote(
          key: key,
          keys: remoteKeysOf(cap),
          deviceId: deviceId,
          capabilityId: id,
          split: true,
          send: (k) => _invoke({'value': k}),
        );
      // A command that takes an id (an app's number on a streaming stick)
      // is one row in front, with the id asked in a sheet.
      case 'text_command' when valueParam['pattern'] != null:
        final (title, help) = splitLabel('${cap['label']}');
        return OmniListRow(
          key: key,
          icon: actionIconOf(cap),
          title: title,
          subtitle: help,
          chevron: true,
          onTap: () => SheetTemplate.show<void>(
            context,
            builder: (sheet) => SheetTemplate(
              title: title,
              subtitle: help,
              children: (_) => [
                OmniSendField(
                  label: idWordsOf(title),
                  fieldKey: ValueKey('text-$deviceId.$id'),
                  sendKey: ValueKey('text-send-$deviceId.$id'),
                  onSend: (text) async {
                    final ok = await _invoke({'value': text});
                    if (ok && sheet.mounted) Navigator.of(sheet).pop();
                    return ok;
                  },
                ),
              ],
            ),
          ),
        );
      case 'text_command':
        return OmniSendField(
          key: key,
          label: '${cap['label']}',
          fieldKey: ValueKey('text-$deviceId.$id'),
          sendKey: ValueKey('text-send-$deviceId.$id'),
          onSend: (text) => _invoke({'value': text}),
        );
      case 'sensor':
        final value = current;
        return OmniListRow(
          key: key,
          icon: OmniIcons.forCapability('sensor'),
          title: '${cap['label']}',
          subtitle: value == null ? 'Not read yet' : null,
          trailing: value == null
              ? null
              : Text(
                  value is bool
                      ? (value ? 'On' : 'Off')
                      : '$value${valueParam['unit'] ?? ''}',
                  key: ValueKey('sensor-$deviceId.$id'),
                  style: OmniText.bodyMedium.tabular.copyWith(
                    color: OmniPalette.of(context).text,
                  ),
                ),
        );
      case 'event':
        return OmniListRow(
          key: key,
          icon: OmniIcons.forCapability('event'),
          title: '${cap['label']}',
        );
      default:
        return OmniListRow(
          key: key,
          title: '${cap['label']}',
          subtitle: 'Not supported in the app yet',
        );
    }
  }
}

/// A form for an action that takes params: a number field with its range,
/// a dropdown for a fixed list, a switch for on/off, text otherwise.
class ParamsForm extends StatefulWidget {
  const ParamsForm({
    super.key,
    required this.label,
    required this.params,
    required this.onSubmit,
    this.submitLabel,
    this.initial = const {},
    this.heading = true,
    this.choices = const {},
  });

  /// Shows [label] above the fields. Off inside a sheet titled with it.
  final bool heading;

  /// For a text param, a list to pick its value from (the phone's apps
  /// for an app's package). The field stays for a value not listed.
  final Map<String, Future<List<ParamChoice>> Function()> choices;

  final String label;
  final Map<String, Json> params;
  final Future<bool> Function(Json params) onSubmit;

  /// The button's text, `Send <label>` when null.
  final String? submitLabel;

  /// Values to start from, for editing params already chosen.
  final Json initial;

  @override
  State<ParamsForm> createState() => _ParamsFormState();
}

class _ParamsFormState extends State<ParamsForm> {
  late final _text = {
    for (final e in widget.params.entries)
      if (e.value['type'] != 'boolean' && e.value['values'] == null)
        e.key: TextEditingController(
          text: widget.initial[e.key] == null ? '' : '${widget.initial[e.key]}',
        ),
  };
  late final _choice = <String, Object?>{
    for (final e in widget.initial.entries)
      if (!_text.containsKey(e.key)) e.key: e.value,
  };

  /// The words for a value picked from a list, by param.
  final _picked = <String, String>{};

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// The params to send, or null while a required one is missing or a
  /// number is out of its range.
  Json? get _values {
    final out = <String, Object?>{};
    for (final e in widget.params.entries) {
      final spec = e.value;
      final Object? value;
      if (_text[e.key] case final c?) {
        final text = c.text.trim();
        if (text.isEmpty) {
          value = null;
        } else if (spec['type'] == 'number') {
          final n = num.tryParse(text);
          if (n == null || _outOfRange(spec, n)) return null;
          value = n;
        } else {
          value = text;
        }
      } else {
        value = _choice[e.key] ?? (spec['type'] == 'boolean' ? false : null);
      }
      if (value == null) {
        if (spec['optional'] != true) return null;
        continue;
      }
      out[e.key] = value;
    }
    return out;
  }

  static bool _outOfRange(Json spec, num n) =>
      (spec['min'] is num && n < (spec['min'] as num)) ||
      (spec['max'] is num && n > (spec['max'] as num));

  String? _rangeHelp(Json spec) => switch ((spec['min'], spec['max'])) {
    (final num min, final num max) => '$min to $max',
    (final num min, _) => 'at least $min',
    (_, final num max) => 'at most $max',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final values = _values;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: omniFlow(context, [
        if (widget.heading)
          Padding(
            padding: const EdgeInsets.only(top: OmniSpace.sm),
            child: Text(widget.label),
          ),
        for (final e in widget.params.entries)
          if (_text[e.key] case final c?) ...[
            if (widget.choices[e.key] case final load?)
              OmniListRow(
                key: ValueKey('param-${e.key}-pick'),
                icon: OmniIcons.search,
                title: 'Choose from the list',
                subtitle: _picked[e.key],
                chevron: true,
                onTap: () async {
                  final choice = await showOmniSheet<ParamChoice>(
                    context,
                    builder: (_) => ChoiceSheet(
                      title: ParamControls.choiceTitleOf(e.key),
                      load: load,
                    ),
                  );
                  if (choice == null || !mounted) return;
                  setState(() {
                    c.text = choice.value;
                    _picked[e.key] = choice.label;
                  });
                },
              ),
            OmniTextField(
              fieldKey: ValueKey('param-${e.key}'),
              controller: c,
              kind: e.value['type'] == 'number'
                  ? OmniFieldKind.number
                  : OmniFieldKind.text,
              label: e.value['optional'] == true
                  ? '${ParamControls.labelOf(e.key)} (optional)'
                  : ParamControls.labelOf(e.key),
              helper: _rangeHelp(e.value),
              error: switch (num.tryParse(c.text.trim())) {
                final n? when _outOfRange(e.value, n) =>
                  'Must be ${_rangeHelp(e.value)}',
                null
                    when e.value['type'] == 'number' &&
                        c.text.trim().isNotEmpty =>
                  'Must be a number',
                _ => null,
              },
              onChanged: (_) => setState(() {}),
            ),
          ] else if (e.value['values'] case final List options)
            DropdownButtonFormField<Object>(
              key: ValueKey('param-${e.key}'),
              initialValue: _choice[e.key],
              decoration: InputDecoration(
                labelText: ParamControls.labelOf(e.key),
              ),
              items: [
                for (final o in options)
                  DropdownMenuItem(
                    value: o as Object,
                    child: Text(o is String ? _words(o) : '$o'),
                  ),
              ],
              onChanged: (v) => setState(() => _choice[e.key] = v),
            )
          else
            SwitchListTile(
              key: ValueKey('param-${e.key}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(ParamControls.labelOf(e.key)),
              value: _choice[e.key] == true,
              onChanged: (v) => setState(() => _choice[e.key] = v),
            ),
        OmniButton(
          key: ValueKey('params-run-${widget.label}'),
          label: widget.submitLabel ?? widget.label,
          onPressed: values == null ? null : () => widget.onSubmit(values),
        ),
      ]),
    );
  }
}

/// The icon of an action or switch: the manifest's own, else one for
/// what its id says it does, else the generic action icon.
IconData actionIconOf(Json cap) {
  if (OmniIcons.forManifestIcon(cap['icon'] as String?) case final named?) {
    return named;
  }
  final id = '${cap['id']}'.toLowerCase();
  for (final (words, icon) in _actionIcons) {
    if (words.any(id.contains)) return icon;
  }
  return OmniIcons.forCapability(cap['type'] == 'toggle' ? 'toggle' : 'action');
}

const _actionIcons = <(List<String>, IconData)>[
  (['speak', 'say'], Symbols.record_voice_over_rounded),
  (['vibrat'], Symbols.vibration_rounded),
  (['torch', 'flash'], Symbols.flashlight_on_rounded),
  (['dnd', 'disturb'], Symbols.do_not_disturb_on_rounded),
  (['sound', 'ring'], Symbols.notifications_active_rounded),
  (['volume'], Symbols.volume_up_rounded),
  (['media'], Symbols.play_pause_rounded),
  (['open_app', 'launch'], OmniIcons.apps),
  (['link', 'url'], Symbols.link_rounded),
  (['alarm'], Symbols.alarm_rounded),
  (['timer'], Symbols.timer_rounded),
  (['message', 'notify'], Symbols.chat_rounded),
];

/// An option value as words: `long_press` reads "Long press".
String _words(String key) {
  final spaced = key
      .replaceAll('_', ' ')
      .replaceAllMapped(RegExp('([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .toLowerCase();
  return spaced.isEmpty
      ? key
      : '${spaced[0].toUpperCase()}${spaced.substring(1)}';
}

/// The remote keys a text command takes, from its `value` param's list,
/// or none for a command that takes free text.
List<String> remoteKeysOf(Json cap) {
  final params = cap['params'];
  final value = params is Map ? params['value'] : null;
  final values = value is Map ? value['values'] : null;
  return [
    for (final v in values is List ? values : const [])
      ?(v is String ? v : null),
  ];
}

/// A key or an action's id folded for matching: `VolumeUp`, `volume_up`
/// and `volumeup` are one key, and an action named for a key's job
/// (`play_pause`, `mute`) is that key.
String foldedKey(String name) {
  final folded = name.replaceAll('_', '').toLowerCase();
  return const {
        'playpause': 'play',
        'mute': 'volumemute',
        'select': 'ok',
        'enter': 'ok',
      }[folded] ??
      folded;
}

/// A label as a title and its note: "Open an app by its Roku id (12 is
/// Netflix)" is ("Open an app by its Roku id", "12 is Netflix").
(String, String?) splitLabel(String label) {
  final cut = label.indexOf(' (');
  if (cut <= 0 || !label.endsWith(')')) return (label, null);
  return (label.substring(0, cut), label.substring(cut + 2, label.length - 1));
}

/// What a field for an id is called, from its command's title: "Open an
/// app by its Roku id" asks for the "Roku id".
String idWordsOf(String title) {
  final at = title.lastIndexOf(' by its ');
  if (at < 0) return title;
  final words = title.substring(at + ' by its '.length);
  return words.isEmpty ? title : words[0].toUpperCase() + words.substring(1);
}

/// A remote's keys from its capability, as the engine names them: the
/// arrows and OK ("ok", "Select") on the D-pad, the keys with a clear
/// icon (back, home, menu, play) as icons, and any other key in words.
/// The key sent is always the engine's own name. With [split] the keys
/// every session uses stay in front and the rest sit under More buttons,
/// as the TV page has them.
class _Remote extends StatelessWidget {
  const _Remote({
    super.key,
    required this.keys,
    required this.deviceId,
    required this.capabilityId,
    required this.send,
    this.split = false,
  });

  final List<String> keys;
  final String deviceId;
  final String capabilityId;
  final Future<bool> Function(String key) send;
  final bool split;

  /// The keys in front of a split remote, beside the D-pad, in this order.
  static const front = [
    'back',
    'home',
    'menu',
    'play',
    'volumedown',
    'volumemute',
    'volumeup',
  ];

  static const _pad = {
    'up': OmniDPadKey.up,
    'down': OmniDPadKey.down,
    'left': OmniDPadKey.left,
    'right': OmniDPadKey.right,
    'ok': OmniDPadKey.ok,
    'select': OmniDPadKey.ok,
    'enter': OmniDPadKey.ok,
  };

  static final _icons = <String, (IconData, String)>{
    'back': (Symbols.arrow_back_rounded, 'Back'),
    'home': (OmniIcons.home, 'Home'),
    'menu': (Symbols.menu_rounded, 'Menu'),
    'contextmenu': (Symbols.menu_rounded, 'Menu'),
    'info': (OmniIcons.info, 'Info'),
    'play_pause': (Symbols.play_pause_rounded, 'Play or pause'),
    'playpause': (Symbols.play_pause_rounded, 'Play or pause'),
    'mute': (Symbols.volume_off_rounded, 'Mute'),
    'power': (OmniIcons.power, 'Power'),
    'play': (Symbols.play_pause_rounded, 'Play or pause'),
    'volumemute': (Symbols.volume_off_rounded, 'Mute'),
    'volumeup': (Symbols.volume_up_rounded, 'Volume up'),
    'volumedown': (Symbols.volume_down_rounded, 'Volume down'),
    'rev': (Symbols.fast_rewind_rounded, 'Rewind'),
    'fwd': (Symbols.fast_forward_rounded, 'Fast forward'),
    'search': (OmniIcons.search, 'Search'),
  };

  /// What [k] is called, the same on its key and in the summary.
  static String _wordsOf(String k) =>
      (_icons[k.toLowerCase()] ?? _icons[foldedKey(k)])?.$2 ?? keyWords(k);

  Widget _key(String k) {
    final named = _icons[k.toLowerCase()] ?? _icons[foldedKey(k)];
    if (named case (final icon, final label)) {
      return OmniRemoteKey(
        key: ValueKey('remote-$deviceId.$capabilityId.$k'),
        label: label,
        icon: icon,
        onTap: () => send(k),
      );
    }
    return OmniRemoteKey(
      key: ValueKey('remote-$deviceId.$capabilityId.$k'),
      label: keyWords(k),
      text: keyWords(k),
      onTap: () => send(k),
    );
  }

  Widget _grid(List<String> keys) => OmniRemoteKeyGrid(
    columns: keys.length < 3 ? keys.length : 3,
    children: [for (final k in keys) _key(k)],
  );

  @override
  Widget build(BuildContext context) {
    final pad = <OmniDPadKey, String>{
      for (final k in keys) ?_pad[k.toLowerCase()]: k,
    };
    final keysLeft = [
      for (final k in keys)
        if (!_pad.containsKey(k.toLowerCase())) k,
    ];
    final inFront = split
        ? [
            for (final f in front)
              ...keysLeft.where((k) => foldedKey(k) == f).take(1),
          ]
        : keysLeft;
    final rest = split
        ? [
            for (final k in keysLeft)
              if (!inFront.contains(k)) k,
          ]
        : const <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pad.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: OmniGap.item),
            child: OmniDPad(
              keys: {
                for (final p in pad.keys)
                  p: ValueKey('remote-$deviceId.$capabilityId.${pad[p]}'),
              },
              onPress: (p, {long = false}) {
                if (pad[p] case final name?) unawaited(send(name));
              },
            ),
          ),
        if (inFront.isNotEmpty)
          Padding(
            // Clear of the next control, which the page places by hand.
            padding: const EdgeInsets.only(bottom: OmniGap.item),
            child: _grid(inFront),
          ),
        if (rest.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: OmniGap.item),
            child: OmniDisclosure(
              key: ValueKey('remote-more-$deviceId.$capabilityId'),
              icon: OmniIcons.more,
              title: 'More buttons',
              summary: [for (final k in rest.take(3)) _wordsOf(k)].join(', '),
              children: [_grid(rest)],
            ),
          ),
      ],
    );
  }
}

/// A key name as words: `channel_up` and `ChannelUp` read "Channel up",
/// and a short name in capitals keeps them: `InputHDMI1` reads "Input
/// HDMI 1".
String keyWords(String key) {
  final words = key
      .replaceAll('_', ' ')
      .replaceAllMapped(RegExp('([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(
        RegExp('([A-Z]+)([A-Z][a-z])'),
        (m) => '${m[1]} ${m[2]}',
      )
      .replaceAllMapped(RegExp('([A-Za-z])([0-9])'), (m) => '${m[1]} ${m[2]}')
      .split(' ')
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return key;
  return [
    for (final (i, w) in words.indexed)
      // An all-capitals word of two or more letters is a name (HDMI, AV).
      if (w.length > 1 && w == w.toUpperCase() && RegExp('[A-Z]').hasMatch(w))
        w
      else if (i == 0)
        '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}'
      else
        w.toLowerCase(),
  ].join(' ');
}
