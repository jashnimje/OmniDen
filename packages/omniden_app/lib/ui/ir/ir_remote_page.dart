import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../api/ir_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import '../devices/device_sections.dart' show deviceSections, liveDevice;
import '../tv/tv_widgets.dart';

/// The icons the IR screens add.
abstract final class IrIcons {
  static const remote = OmniIcons.remote;
  static const ac = Symbols.ac_unit_rounded;
  static const box = Symbols.router_rounded;
  static const minus = Symbols.remove_rounded;
  static const plus = Symbols.add_rounded;
}

Future<void> openIrRemote(BuildContext context, String id) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => IrRemotePage(id: id)));

/// An IR remote thing: a TV or set-top box's keys from its codeset, or an
/// air conditioner's power, temperature, mode, fan and swing. Each tap
/// sends through the thing's sender (the phone's IR blaster or a board).
class IrRemotePage extends ConsumerStatefulWidget {
  const IrRemotePage({super.key, required this.id});

  final String id;

  @override
  ConsumerState<IrRemotePage> createState() => _IrRemotePageState();
}

class _IrRemotePageState extends ConsumerState<IrRemotePage> {
  IrRemoteView? _remote;
  String? _loadError;

  /// The AC state as last sent, shown at once while the next send runs.
  Json? _ac;
  var _sending = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<Json> _call(String command, Json args) =>
      ref.read(engineClientProvider).call(command, args);

  Future<void> _load() async {
    final r = await _call(IrCalls.remote, IrCalls.idArgs(widget.id));
    if (!mounted) return;
    setState(() {
      if (r['ok'] == true) {
        _remote = IrCalls.remoteOf(r);
        _ac = _remote!.ac?.state;
        _loadError = null;
      } else {
        _loadError = errorMessage(r);
      }
    });
  }

  Future<void> _key(String key) async {
    final r = await _call(IrCalls.send, IrCalls.keyArgs(widget.id, key));
    if (r['ok'] != true && mounted) showMessage(errorMessage(r));
  }

  Future<void> _setAc({
    bool? power,
    String? mode,
    int? temperature,
    String? fan,
    bool? swing,
  }) async {
    if (_sending) return;
    final before = _ac;
    setState(() {
      _sending = true;
      _ac = {
        ...?before,
        // Any setting turns an AC that is off on, as its remote does.
        'power': power ?? true,
        'mode': ?mode,
        'temperature': ?temperature,
        'fan': ?fan,
        'swing': ?swing,
      };
    });
    final r = await _call(
      IrCalls.ac,
      IrCalls.acArgs(
        widget.id,
        power: power,
        mode: mode,
        temperature: temperature,
        fan: fan,
        swing: swing,
      ),
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (r['ok'] == true && r['ac'] is Map) {
        _ac = Json.from(r['ac'] as Map);
      } else if (r['ok'] != true) {
        _ac = before;
      }
    });
    if (r['ok'] != true) showMessage(errorMessage(r));
  }

  @override
  Widget build(BuildContext context) {
    final remote = _remote;
    final ac = remote?.ac;
    return DetailPage(
      key: const ValueKey('ir-remote-page'),
      title: remote?.name ?? 'Remote',
      state: remote != null
          ? const OmniLoad.data()
          : _loadError != null
          ? OmniLoad.error(_loadError!, _load)
          : const OmniLoad.loading(),
      banners: [
        if (remote?.senderProblem case final problem?)
          OmniBanner.warning(problem, key: const ValueKey('ir-sender-problem')),
      ],
      hero: remote == null
          ? null
          : ac != null
          ? _AcHero(
              state: _ac ?? ac.state,
              codeset: '${remote.codeset['name']}',
              onPower: _sending
                  ? null
                  : () => _setAc(power: _ac?['power'] != true),
            )
          : OmniHeroCard(
              key: const ValueKey('ir-remote-hero'),
              icon: remote.codeset['kind'] == 'stb'
                  ? IrIcons.box
                  : OmniIcons.tv,
              title: '${remote.codeset['name']}',
              subtitle: 'Point the phone at it. Each key sends infrared.',
            ),
      children: (context) => remote == null
          ? const []
          : ac != null
          ? _acControls(context, ac, _ac ?? ac.state)
          : _keys(context, remote),
      sections: switch (liveDevice(ref, widget.id)) {
        final device? => (_) => deviceSections(ref, device),
        null => null,
      },
    );
  }

  /// [key] as a remote key: its [icon] with [text], or its word alone.
  Widget _button(String key, String label, {IconData? icon, String? text}) =>
      OmniRemoteKey(
        key: ValueKey('ir-key-$key'),
        label: label,
        icon: icon,
        text: text ?? (icon == null ? label : null),
        onTap: () => _key(key),
      );

  static const _icons = <String, IconData>{
    'power': OmniIcons.power,
    'power_on': OmniIcons.power,
    'power_off': OmniIcons.power,
    'input': TvIcons.input,
    'home': OmniIcons.home,
    'menu': TvIcons.menu,
    'back': TvIcons.back,
    'exit': OmniIcons.close,
    'info': TvIcons.info,
  };

  static const _arrows = {
    OmniDPadKey.up: 'up',
    OmniDPadKey.down: 'down',
    OmniDPadKey.left: 'left',
    OmniDPadKey.right: 'right',
    OmniDPadKey.ok: 'ok',
  };

  List<Widget> _keys(BuildContext context, IrRemoteView remote) {
    final keys = remote.keys;
    Widget? key(String k, {String? text}) => keys.containsKey(k)
        ? _button(k, keys[k]!, icon: _icons[k], text: text)
        : null;
    List<Widget> some(List<Widget?> ws) => [for (final w in ws) ?w];
    Widget? row(List<Widget> ws) =>
        ws.isEmpty ? null : OmniRemoteKeyGrid(columns: ws.length, children: ws);
    // One face per row, as on the TV's remote: icon and word on the power
    // row, icons on the menu row, words on the volume and channel rows.
    final top = some([
      key('power', text: 'Power'),
      key('power_on', text: 'On'),
      key('power_off', text: 'Off'),
      key('input', text: 'Input'),
    ]);
    final nav = some([
      key('back'),
      key('home'),
      key('menu'),
      key('exit'),
      key('info'),
    ]);
    final volume = some([
      key('volume_down', text: 'Vol −'),
      key('mute', text: 'Mute'),
      key('volume_up', text: 'Vol +'),
    ]);
    final channels = some([
      key('channel_down', text: 'CH −'),
      key('channel_up', text: 'CH +'),
    ]);
    final known = {
      'power', 'power_on', 'power_off', 'input', 'up', 'down', 'left', //
      'right', 'ok', 'back', 'home', 'menu', 'exit', 'info', 'volume_down',
      'mute', 'volume_up', 'channel_down', 'channel_up',
      for (var d = 0; d <= 9; d++) 'digit_$d',
    };
    final learned = [
      for (final MapEntry(:key, :value) in keys.entries)
        if (!known.contains(key)) _button(key, value),
    ];
    return [
      ?row(top),
      if (keys.containsKey('ok'))
        OmniDPad(
          okLabel: keys['ok']!,
          keys: {
            for (final MapEntry(key: part, value: k) in _arrows.entries)
              part: ValueKey('ir-key-$k'),
          },
          // A codeset without an arrow leaves that part of the ring still.
          onPress: (part, {long = false}) {
            final k = _arrows[part]!;
            if (keys.containsKey(k)) unawaited(_key(k));
          },
        ),
      ?row(nav),
      ?row(volume),
      ?row(channels),
      if (remote.digits)
        OmniSection(
          title: 'Numbers',
          children: [
            OmniRemoteKeyGrid(
              columns: 3,
              children: [
                for (final d in [1, 2, 3, 4, 5, 6, 7, 8, 9]) key('digit_$d')!,
                const SizedBox.shrink(),
                key('digit_0')!,
                const SizedBox.shrink(),
              ],
            ),
          ],
        ),
      if (learned.isNotEmpty)
        OmniSection(
          title: 'Learned buttons',
          children: [OmniRemoteKeyGrid(columns: 2, children: learned)],
        ),
    ];
  }

  static String _words(String value) =>
      value.isEmpty ? value : value[0].toUpperCase() + value.substring(1);

  List<Widget> _acControls(BuildContext context, IrAcView ac, Json state) {
    final temperature = state['temperature'] as int? ?? ac.temperature;
    final mode = '${state['mode'] ?? ac.mode}';
    final fan = '${state['fan'] ?? ac.fan}';
    final swing = state['swing'] == true;
    final busy = _sending;
    return [
      OmniSection(
        title: 'Temperature',
        children: [
          Row(
            children: [
              Expanded(
                child: OmniRemoteKey(
                  key: const ValueKey('ir-ac-colder'),
                  label: 'Colder',
                  icon: IrIcons.minus,
                  onTap: busy || temperature <= ac.minTemperature
                      ? null
                      : () => _setAc(temperature: temperature - 1),
                ),
              ),
              Expanded(
                flex: 2,
                child: Center(
                  child: Text(
                    '$temperature °C',
                    key: const ValueKey('ir-ac-temperature'),
                    style: OmniText.headlineMedium.copyWith(
                      color: OmniPalette.of(context).text,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: OmniRemoteKey(
                  key: const ValueKey('ir-ac-warmer'),
                  label: 'Warmer',
                  icon: IrIcons.plus,
                  onTap: busy || temperature >= ac.maxTemperature
                      ? null
                      : () => _setAc(temperature: temperature + 1),
                ),
              ),
            ],
          ),
        ],
      ),
      const OmniSectionHeader('Mode'),
      OmniSegmented<String>(
        key: const ValueKey('ir-ac-mode'),
        segments: [
          for (final m in ac.modes)
            OmniSegment(m, _words(m), key: ValueKey('ir-ac-mode-$m')),
        ],
        selected: mode,
        onChanged: (m) {
          if (!busy && m != mode) unawaited(_setAc(mode: m));
        },
      ),
      const OmniSectionHeader('Fan'),
      OmniSegmented<String>(
        key: const ValueKey('ir-ac-fan'),
        segments: [
          for (final f in ac.fans)
            OmniSegment(f, _words(f), key: ValueKey('ir-ac-fan-$f')),
        ],
        selected: fan,
        onChanged: (f) {
          if (!busy && f != fan) unawaited(_setAc(fan: f));
        },
      ),
      OmniListGroup.collection(
        children: [
          OmniSwitchRow(
            key: const ValueKey('ir-ac-swing'),
            icon: Symbols.swap_vert_rounded,
            title: 'Swing',
            subtitle: 'The vanes move up and down',
            value: swing,
            onChanged: busy ? null : (on) => _setAc(swing: on),
          ),
        ],
      ),
      Text(
        'An air conditioner does not answer back, so this shows what '
        'Omni Den last sent.',
        style: OmniText.captionOf(context),
      ),
    ];
  }
}

/// The AC's power and what it is set to, at a glance.
class _AcHero extends StatelessWidget {
  const _AcHero({
    required this.state,
    required this.codeset,
    required this.onPower,
  });

  final Json state;
  final String codeset;
  final VoidCallback? onPower;

  @override
  Widget build(BuildContext context) {
    final on = state['power'] == true;
    return OmniHeroCard(
      key: const ValueKey('ir-ac-hero'),
      icon: IrIcons.ac,
      title: on ? '${state['temperature'] ?? 24} °C' : 'Off',
      subtitle: on
          ? '${_IrRemotePageState._words('${state['mode'] ?? 'cool'}')}, '
                'fan ${state['fan'] ?? 'auto'}'
          : codeset,
      trailing: OmniPowerButton(
        key: const ValueKey('ir-ac-power'),
        on: on,
        size: OmniTarget.primary,
        onPressed: onPower,
      ),
    );
  }
}
