import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';

import '../../api/tv_calls.dart';
import '../../state/providers.dart' show showMessage;
import '../design/design.dart';
import 'tv_controller.dart';
import 'tv_mouse.dart';
import 'tv_widgets.dart';

/// One remote button, placed by its Android key code so the layout holds
/// whatever names the engine's catalog gives the keys.
class RemoteKey {
  const RemoteKey(this.keycode, this.label, [this.icon, this.text]);

  final int keycode;

  /// Read out, and shown when the key has no [icon] or carries [text].
  final String label;
  final IconData? icon;

  /// A short word drawn next to the icon ("Back", "Vol −").
  final String? text;
}

/// The remote (docs/design/ui-system-design.md, Decision 4): in front, the
/// D-pad with OK (or a touchpad that turns swipes into its keys) and the
/// keys pressed every time, Back, Home, Menu and Play or pause, then the
/// volume and Mute. Power is in the page header only. More buttons, on the
/// same page, holds the rest: rewind and forward, the channels and the
/// input, the number pad, voice, the colour keys, the guide, and the
/// gamepad and the mouse. Typing and the app row sit under it, one row
/// each.
abstract final class RemoteLayout {
  static const power = RemoteKey(26, 'Power', OmniIcons.power);
  static const input = RemoteKey(178, 'Input', null, 'Input');
  static const home = RemoteKey(3, 'Home', OmniIcons.home);
  static const assistant = RemoteKey(219, 'Assistant', TvIcons.mic);
  static const top = [power, input, home, assistant];

  static const up = RemoteKey(19, 'Up', TvIcons.up);
  static const down = RemoteKey(20, 'Down', TvIcons.down);
  static const left = RemoteKey(21, 'Left', TvIcons.left);
  static const right = RemoteKey(22, 'Right', TvIcons.right);
  static const ok = RemoteKey(23, 'OK');

  static const back = RemoteKey(4, 'Back', TvIcons.back, 'Back');
  static const menu = RemoteKey(82, 'Menu', TvIcons.menu, 'Menu');
  static const info = RemoteKey(165, 'Info', TvIcons.info, 'Info');
  static const volumeDown = RemoteKey(25, 'Volume down', null, 'Vol −');
  static const mute = RemoteKey(164, 'Mute', null, 'Mute');
  static const volumeUp = RemoteKey(24, 'Volume up', null, 'Vol +');
  static const previous = RemoteKey(88, 'Previous', TvIcons.previous);
  static const playPause = RemoteKey(85, 'Play or pause', TvIcons.playPause);
  static const next = RemoteKey(87, 'Next', TvIcons.next);
  static const middle = [
    back,
    menu,
    info,
    volumeDown,
    mute,
    volumeUp,
    previous,
    playPause,
    next,
  ];

  static const numbers = [
    RemoteKey(8, '1'),
    RemoteKey(9, '2'),
    RemoteKey(10, '3'),
    RemoteKey(11, '4'),
    RemoteKey(12, '5'),
    RemoteKey(13, '6'),
    RemoteKey(14, '7'),
    RemoteKey(15, '8'),
    RemoteKey(16, '9'),
    RemoteKey(67, 'Delete', TvIcons.backspace),
    RemoteKey(7, '0'),
    RemoteKey(66, 'Enter', TvIcons.enter),
  ];

  /// The four colour keys wear the colour printed on a real remote, so
  /// these stay fixed whatever the Appearance setting is.
  static const colors = [
    (RemoteKey(183, 'Red'), RemoteKeyColours.red),
    (RemoteKey(184, 'Green'), RemoteKeyColours.green),
    (RemoteKey(185, 'Yellow'), RemoteKeyColours.yellow),
    (RemoteKey(186, 'Blue'), RemoteKeyColours.blue),
  ];
  static const channels = [
    RemoteKey(167, 'Channel down', TvIcons.down, 'CH'),
    RemoteKey(229, 'Last channel', TvIcons.lastChannel, 'Last'),
    RemoteKey(166, 'Channel up', TvIcons.up, 'CH'),
  ];
  static const inputs = [
    RemoteKey(243, 'HDMI 1'),
    RemoteKey(244, 'HDMI 2'),
    RemoteKey(245, 'HDMI 3'),
    RemoteKey(246, 'HDMI 4'),
  ];
  static const more = [
    RemoteKey(172, 'Guide', TvIcons.guide, 'Guide'),
    RemoteKey(175, 'Captions', TvIcons.captions, 'Captions'),
    RemoteKey(176, 'TV settings', OmniIcons.settings, 'Settings'),
    RemoteKey(84, 'Search', OmniIcons.search, 'Search'),
    RemoteKey(187, 'Recent apps', TvIcons.recents, 'Recents'),
    RemoteKey(223, 'Sleep', TvIcons.sleep, 'Sleep'),
    RemoteKey(224, 'Wake', TvIcons.wake, 'Wake'),
  ];
  static const rewind = RemoteKey(89, 'Rewind', TvIcons.rewind);
  static const stop = RemoteKey(86, 'Stop', TvIcons.stop);
  static const fastForward = RemoteKey(90, 'Fast forward', TvIcons.forward);
  static const playback = [rewind, stop, fastForward];

  // A game controller's buttons, by their Android key codes.
  static const a = RemoteKey(96, 'A', null, 'A');
  static const b = RemoteKey(97, 'B', null, 'B');
  static const x = RemoteKey(99, 'X', null, 'X');
  static const y = RemoteKey(100, 'Y', null, 'Y');
  static const l1 = RemoteKey(102, 'L1', null, 'L1');
  static const r1 = RemoteKey(103, 'R1', null, 'R1');
  static const l2 = RemoteKey(104, 'L2', null, 'L2');
  static const r2 = RemoteKey(105, 'R2', null, 'R2');
  static const thumbL = RemoteKey(106, 'Left stick press', null, 'L3');
  static const thumbR = RemoteKey(107, 'Right stick press', null, 'R3');
  static const start = RemoteKey(108, 'Start', null, 'Start');
  static const select = RemoteKey(109, 'Select', null, 'Select');
  static const mode = RemoteKey(110, 'Mode', null, 'Mode');
  static const gamepad = [
    a,
    b,
    x,
    y,
    l1,
    r1,
    l2,
    r2,
    thumbL,
    thumbR,
    start,
    select,
    mode,
  ];

  static const channelDown = RemoteKey(167, 'Channel down', TvIcons.down, 'CH');
  static const channelUp = RemoteKey(166, 'Channel up', TvIcons.up, 'CH');

  /// The rows in front, under the D-pad: icons on the first, words on the
  /// second, so no row mixes the two.
  static const front = [
    [back, home, menu, playPause],
    [volumeDown, mute, volumeUp],
  ];

  /// Under More buttons, first: playback, the channels and the input,
  /// voice and the keys that have no place in front.
  static const moreRows = [
    [rewind, stop, fastForward],
    [channelDown, lastChannel, channelUp],
    [input, assistant],
    [previous, info, next],
  ];

  static const lastChannel = RemoteKey(
    229,
    'Last channel',
    TvIcons.lastChannel,
    'Last',
  );

  static final placed = <int>{
    for (final k in [
      ...top,
      ...gamepad,
      up,
      down,
      left,
      right,
      ok,
      ...middle,
      ...numbers,
      for (final c in colors) c.$1,
      ...channels,
      ...inputs,
      ...more,
      ...playback,
    ])
      k.keycode,
  };
}

enum _RemoteMode {
  remote('Buttons', OmniIcons.remote, 'The remote\'s keys'),
  gamepad('Gamepad', OmniIcons.gamepad, 'A game controller\'s buttons'),
  mouse('Mouse', OmniIcons.action, 'A pointer you move with a finger');

  /// The mouse moves a pointer, which only ADB can.
  bool takes(TvController tv) => this != mouse || tv.adb;

  const _RemoteMode(this.label, this.icon, this.how);

  final String label;
  final IconData icon;
  final String how;
}

class TvRemoteTab extends StatefulWidget {
  const TvRemoteTab({
    super.key,
    required this.tv,
    this.active = true,
    this.sections = const [],
  });

  final TvController tv;

  /// Whether the tab is on screen: the mouse's picture only reads then.
  final bool active;

  /// The page's collapsed sections, under More buttons: TV tools,
  /// Automations, Activity and More settings.
  final List<Widget> sections;

  @override
  State<TvRemoteTab> createState() => _TvRemoteTabState();
}

class _TvRemoteTabState extends State<TvRemoteTab> {
  final _text = TextEditingController();

  /// A remote, a game controller, or a touchpad that moves a pointer.
  var _mode = _RemoteMode.remote;

  /// The D-pad, or a touchpad whose swipes press its keys.
  var _touchpad = false;

  /// The apps the TV can open, or null until the TV says.
  List<LaunchableApp>? _apps;

  TvController get tv => widget.tv;

  /// Whether a text is on its way, so a second Send does not type it twice.
  var _sending = false;

  /// What the app row was last read for: the route and the app in front.
  /// A TV that was asleep, a route that changed or an app not in the row
  /// reads the row again (`remote.apps` lists the apps the TV opened).
  (bool, String?)? _appsFor;
  var _loadingApps = false;

  @override
  void initState() {
    super.initState();
    tv.addListener(_maybeReloadApps);
    unawaited(_loadApps());
  }

  @override
  void didUpdateWidget(TvRemoteTab old) {
    super.didUpdateWidget(old);
    if (!identical(old.tv, tv)) {
      old.tv.removeListener(_maybeReloadApps);
      tv.addListener(_maybeReloadApps);
    }
    if (!_mode.takes(tv)) _mode = _RemoteMode.remote;
  }

  @override
  void dispose() {
    tv.removeListener(_maybeReloadApps);
    _text.dispose();
    super.dispose();
  }

  void _maybeReloadApps() {
    if (_loadingApps || tv.offline != null) return;
    final now = (tv.viaRemote, tv.state.app);
    // Asked once for what is in front now: an app the row does not list
    // (the TV's own home screen) or a TV that did not say is not asked
    // again on every state read, only once something changed.
    if (now == _appsFor) return;
    final apps = _apps;
    final stale =
        apps == null ||
        now.$1 != _appsFor?.$1 ||
        (now.$2 != null && apps.every((a) => a.package != now.$2));
    if (stale) unawaited(_loadApps());
  }

  Future<void> _loadApps() async {
    _loadingApps = true;
    final asked = (tv.viaRemote, tv.state.app);
    final List<LaunchableApp>? apps;
    try {
      apps = await tv.launchable();
    } finally {
      _loadingApps = false;
    }
    _appsFor = asked;
    if (!mounted || apps == null) return;
    for (final a in apps) {
      if (a.label != null) tv.appLabels[a.package] = a.label!;
    }
    setState(() => _apps = apps);
  }

  /// Presses [k], with a tap felt under the finger, or holds it.
  void _press(RemoteKey k, {bool long = false}) {
    unawaited(
      long ? HapticFeedback.mediumImpact() : HapticFeedback.selectionClick(),
    );
    unawaited(tv.key(k.keycode, longPress: long));
  }

  /// [k] as an [OmniRemoteKey]: its icon, its word, or both. [iconOnly]
  /// drops the word, for a row of icons.
  Widget _key(
    RemoteKey k, {
    Color? background,
    Color? foreground,
    bool iconOnly = false,
  }) => OmniRemoteKey(
    key: ValueKey('key-${k.keycode}'),
    label: k.label,
    icon: k.icon,
    text: k.icon != null && iconOnly
        ? null
        : (k.text ?? (k.icon == null ? k.label : null)),
    background: background,
    foreground: foreground,
    onTap: () => tv.key(k.keycode),
    onLongPress: () => tv.key(k.keycode, longPress: true),
  );

  Future<void> _pickMode() async {
    final picked = await showPickerSheet<_RemoteMode>(
      context,
      title: 'Keys',
      selected: _mode,
      sections: [
        PickerSection([
          for (final m in _RemoteMode.values)
            if (m.takes(tv))
              PickerItem(
                key: ValueKey('tv-remote-mode-${m.name}'),
                value: m,
                title: m.label,
                subtitle: m.how,
                icon: m.icon,
              ),
        ]),
      ],
    );
    if (picked != null && mounted) setState(() => _mode = picked);
  }

  Future<void> _sendText() async {
    final text = _text.text;
    if (text.isEmpty || _sending) return;
    _sending = true;
    unawaited(HapticFeedback.selectionClick());
    try {
      final sent = await tv.typeText(
        text,
        // Letters plain typing cannot send need the helper's keyboard on
        // the TV: say so in plain words, with the button that installs it.
        needsHelper: () => showMessage(
          'The TV needs Omni Den\'s helper to type that.',
          action: 'Install it',
          onAction: () {
            if (mounted) unawaited(installTvHelper(context, tv));
          },
        ),
      );
      if (!sent || !mounted) return;
      // Keep anything typed while it was on its way.
      final now = _text.text;
      _text.text = now.startsWith(text) ? now.substring(text.length) : now;
    } finally {
      _sending = false;
    }
  }

  /// The box that types on the TV, into whatever field has focus there.
  Widget _textBox(BuildContext context) => OmniTextField(
    label: 'Type on the TV',
    hint: 'Into the box in focus on the TV',
    fieldKey: const ValueKey('tv-text'),
    controller: _text,
    maxLength: TvCalls.maxText,
    textInputAction: TextInputAction.send,
    onSubmitted: (_) => _sendText(),
    action: OmniIconAction(
      key: const ValueKey('tv-text-send'),
      icon: TvIcons.send,
      label: 'Type it on the TV',
      color: OmniPalette.of(context).accent,
      onPressed: _sendText,
    ),
  );

  /// The apps the TV can open, one tap each.
  Widget _appRow(BuildContext context) {
    final apps = _apps;
    if (apps == null) return const SizedBox.shrink();
    return OmniSection(
      key: const ValueKey('tv-app-row'),
      title: 'Apps',
      children: [
        if (apps.isEmpty)
          Text(
            'Apps you open on the TV show here.',
            style: OmniText.captionOf(context),
          )
        else
          // A row as tall as its tallest name, so large text is not cut.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, app) in apps.indexed) ...[
                  if (i > 0) const SizedBox(width: OmniSpace.sm),
                  _appButton(context, app),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _appButton(BuildContext context, LaunchableApp app) {
    final name = appNameOf(app.package, label: app.label);
    final tile = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: OmniSpace.xs),
        AppBadge(package: app.package, name: name, size: OmniTarget.primary),
        const SizedBox(height: OmniSpace.xs),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: OmniText.captionOf(context),
        ),
      ],
    );
    return Semantics(
      button: true,
      label: 'Open $name',
      excludeSemantics: true,
      onTap: () => _launch(app.package),
      child: InkWell(
        key: ValueKey('tv-launch-${app.package}'),
        borderRadius: BorderRadius.circular(OmniRadii.card),
        onTap: () => _launch(app.package),
        // The badge with room either side for most names.
        child: SizedBox(width: OmniTarget.primary + OmniSpace.xl, child: tile),
      ),
    );
  }

  void _launch(String package) {
    unawaited(HapticFeedback.selectionClick());
    unawaited(tv.launch(package));
  }

  /// The full remote, one tap down on the same page.
  OmniDisclosure _moreButtons(BuildContext context) => OmniDisclosure(
    key: const ValueKey('tv-more-buttons'),
    storageId: 'tv-more-buttons-${tv.id}',
    icon: OmniIcons.apps,
    title: 'More buttons',
    summary: 'Channels, input, numbers, voice, colours, guide',
    children: [
      const SizedBox(height: OmniSpace.sm),
      OmniRemoteKeyGrid(
        columns: 3,
        children: [
          for (final row in RemoteLayout.moreRows) ...[
            for (final k in row) _key(k),
            for (var i = row.length; i < 3; i++) const SizedBox.shrink(),
          ],
        ],
      ),
      const OmniSectionHeader('Numbers'),
      OmniRemoteKeyGrid(
        key: const ValueKey('tv-number-pad'),
        columns: 3,
        children: [
          for (final k in RemoteLayout.numbers) _key(k, iconOnly: true),
        ],
      ),
      const OmniSectionHeader('Colour keys'),
      OmniRemoteKeyGrid(
        columns: 4,
        children: [
          for (final (k, color) in RemoteLayout.colors)
            _key(k, background: color, foreground: OmniSurface.low),
        ],
      ),
      const OmniSectionHeader('Inputs'),
      OmniRemoteKeyGrid(
        columns: 4,
        children: [for (final k in RemoteLayout.inputs) _key(k)],
      ),
      const OmniSectionHeader('Guide, settings and sleep'),
      OmniRemoteKeyGrid(
        columns: 3,
        children: [for (final k in RemoteLayout.more) _key(k)],
      ),
      for (final g in tv.keyGroups)
        if (g.keys.where((k) => !_isPlaced(k)).toList() case final extra
            when extra.isNotEmpty) ...[
          OmniSectionHeader('More ${g.group} keys'),
          OmniChipRow.wraps(
            children: [
              for (final k in extra)
                OmniFilterChip(
                  key: ValueKey('catalog-${k.key}'),
                  label: k.label,
                  onTap: () => tv.sendKey(name: k.key),
                ),
            ],
          ),
        ],
      const SizedBox(height: OmniSpace.sm),
      OmniListRow(
        key: const ValueKey('tv-remote-mode'),
        icon: _mode.icon,
        title: tv.adb
            ? 'Use it as a gamepad or a mouse'
            : 'Use it as a gamepad',
        subtitle: 'Now: ${_mode.label}',
        chevron: true,
        divider: false,
        onTap: _pickMode,
      ),
      Padding(
        padding: const EdgeInsets.only(top: OmniSpace.xs),
        child: Text(
          'Hold a key to send a long press.',
          style: OmniText.captionOf(context),
        ),
      ),
    ],
  );

  void _pressPad(OmniDPadKey k, {bool long = false}) => tv.key(switch (k) {
    OmniDPadKey.up => RemoteLayout.up.keycode,
    OmniDPadKey.down => RemoteLayout.down.keycode,
    OmniDPadKey.left => RemoteLayout.left.keycode,
    OmniDPadKey.right => RemoteLayout.right.keycode,
    OmniDPadKey.ok => RemoteLayout.ok.keycode,
  }, longPress: long);

  static const _padKeys = {
    OmniDPadKey.up: ValueKey('key-19'),
    OmniDPadKey.down: ValueKey('key-20'),
    OmniDPadKey.left: ValueKey('key-21'),
    OmniDPadKey.right: ValueKey('key-22'),
    OmniDPadKey.ok: ValueKey('key-23'),
  };

  /// The switch between the D-pad and the touchpad, on the pad itself.
  Widget _padSwitch(BuildContext context) => OmniIconAction(
    key: ValueKey(_touchpad ? 'tv-pad-dpad' : 'tv-pad-touch'),
    icon: _touchpad ? OmniIcons.remote : TvIcons.touchpad,
    label: _touchpad ? 'Use the D-pad' : 'Use the touchpad',
    onPressed: () => setState(() => _touchpad = !_touchpad),
  );

  /// The D-pad, or the touchpad, with the switch between them on it.
  Widget _pad(BuildContext context) => Padding(
    key: const ValueKey('tv-pad-mode'),
    padding: const EdgeInsets.symmetric(vertical: OmniSpace.md),
    child: _touchpad
        ? Stack(
            children: [
              _Touchpad(press: _press),
              PositionedDirectional(
                end: OmniSpace.xs,
                bottom: OmniSpace.xs,
                child: _padSwitch(context),
              ),
            ],
          )
        : OmniDPad(
            keys: _padKeys,
            onPress: _pressPad,
            corner: _padSwitch(context),
          ),
  );

  /// The keys pressed every time, under the pad: four icons, then the
  /// volume in words.
  Widget _frontKeys(BuildContext context) => Column(
    key: const ValueKey('tv-front-keys'),
    children: [
      OmniRemoteKeyGrid(
        columns: 4,
        children: [
          for (final k in RemoteLayout.front.first) _key(k, iconOnly: true),
        ],
      ),
      const SizedBox(height: OmniTarget.spacing),
      OmniRemoteKeyGrid(
        columns: 3,
        children: [for (final k in RemoteLayout.front.last) _key(k)],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: tv,
    builder: (context, _) => ListView(
      key: const ValueKey('tv-remote'),
      // In Mouse mode the page holds still, so a drag on the pad moves the
      // pointer instead of the page.
      physics: _mode == _RemoteMode.mouse
          ? const NeverScrollableScrollPhysics()
          : null,
      padding: omniPagePadding(context, OmniInsets.bottom(context)),
      children: [
        if (_mode != _RemoteMode.remote) ...[
          // The way back to the remote's buttons, in front while the
          // gamepad or the mouse is.
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OmniStatusChip(
              key: const ValueKey('tv-remote-mode'),
              icon: _mode.icon,
              label: 'Keys: ${_mode.label}',
              onTap: _pickMode,
            ),
          ),
          const SizedBox(height: OmniSpace.sm),
          if (_mode == _RemoteMode.gamepad)
            ..._gamepadKeys()
          else
            TvMouse(tv: tv, active: widget.active),
        ] else
          ...omniFlow(context, [
            _pad(context),
            _frontKeys(context),
            _moreButtons(context),
            _textBox(context),
            _appRow(context),
            ...widget.sections,
          ]),
      ],
    ),
  );

  /// Laid out like a controller: shoulder pairs at the corners, the D-pad
  /// and the A, B, X, Y diamond side by side at the same size, small select,
  /// mode and start in the middle, and a stick press under each side. Most
  /// Android TV games take these keys; ones that only read a real stick do
  /// not.
  List<Widget> _gamepadKeys() => [
    Row(
      children: [
        _pill(RemoteLayout.l2),
        const SizedBox(width: OmniSpace.sm),
        _pill(RemoteLayout.l1),
        const Spacer(),
        _pill(RemoteLayout.r1),
        const SizedBox(width: OmniSpace.sm),
        _pill(RemoteLayout.r2),
      ],
    ),
    const SizedBox(height: OmniSpace.md),
    Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        OmniDPad(
          size: OmniDPad.compact,
          okSize: 60,
          keys: _padKeys,
          onPress: _pressPad,
        ),
        SizedBox.square(
          dimension: OmniDPad.compact,
          child: Stack(
            children: [
              Align(
                alignment: Alignment.topCenter,
                child: _round(RemoteLayout.y),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: _round(RemoteLayout.x),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: _round(RemoteLayout.b),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: _round(RemoteLayout.a),
              ),
            ],
          ),
        ),
      ],
    ),
    const SizedBox(height: OmniSpace.md),
    Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _pill(RemoteLayout.select, width: 84),
        const SizedBox(width: OmniSpace.md),
        _round(RemoteLayout.mode, size: OmniTarget.min, accent: false),
        const SizedBox(width: OmniSpace.md),
        _pill(RemoteLayout.start, width: 84),
      ],
    ),
    const SizedBox(height: OmniSpace.md),
    Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _round(RemoteLayout.thumbL, accent: false),
        _round(RemoteLayout.thumbR, accent: false),
      ],
    ),
  ];

  /// A round button: the face buttons in accent, the rest plain.
  Widget _round(
    RemoteKey k, {
    double size = OmniTarget.primary,
    bool accent = true,
  }) => _shaped(
    k,
    width: size,
    height: size,
    shape: const CircleBorder(),
    accent: accent,
  );

  /// A shoulder or menu button: a short pill.
  Widget _pill(RemoteKey k, {double width = 72}) => _shaped(
    k,
    width: width,
    height: 44,
    shape: StadiumBorder(side: BorderSide(color: OmniPalette.of(context).line)),
    accent: false,
  );

  Widget _shaped(
    RemoteKey k, {
    required double width,
    required double height,
    required ShapeBorder shape,
    required bool accent,
  }) {
    final palette = OmniPalette.of(context);
    return SizedBox(
      width: width,
      height: height,
      child: Semantics(
        button: true,
        label: k.label,
        excludeSemantics: true,
        onTap: () => _press(k),
        onLongPress: () => _press(k, long: true),
        child: Material(
          key: ValueKey('key-${k.keycode}'),
          color: accent ? palette.accentSoft : palette.card,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _press(k),
            onLongPress: () => _press(k, long: true),
            child: Center(
              child: Text(
                k.text ?? k.label,
                style: accent
                    ? OmniText.titleMedium.copyWith(color: palette.accent)
                    : OmniText.label,
              ),
            ),
          ),
        ),
      ),
    );
  }

  static bool _isPlaced(TvKey k) =>
      k.keycode != null && RemoteLayout.placed.contains(k.keycode);
}

/// A pad that turns a finger into D-pad keys, since the remote protocol
/// has no pointer: each [step] of a swipe presses the arrow it goes
/// toward, a short flick presses it once, a tap is OK and a hold is a long
/// OK. Screen readers get the four arrows and OK as actions.
class _Touchpad extends StatefulWidget {
  const _Touchpad({required this.press});

  final void Function(RemoteKey k, {bool long}) press;

  /// How far a finger moves for each key.
  static const step = 40.0;

  /// The shortest swipe that still presses a key once.
  static const flick = 12.0;

  @override
  State<_Touchpad> createState() => _TouchpadState();
}

class _TouchpadState extends State<_Touchpad> {
  var _travel = 0.0;
  var _sent = 0;

  void _start(DragStartDetails _) {
    _travel = 0;
    _sent = 0;
  }

  void _move(double delta, RemoteKey back, RemoteKey ahead) {
    _travel += delta;
    while (_travel.abs() >= _Touchpad.step) {
      widget.press(_travel > 0 ? ahead : back);
      _travel -= _travel.sign * _Touchpad.step;
      _sent++;
    }
  }

  void _end(RemoteKey back, RemoteKey ahead) {
    if (_sent == 0 && _travel.abs() >= _Touchpad.flick) {
      widget.press(_travel > 0 ? ahead : back);
    }
    _travel = 0;
  }

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    void key(RemoteKey k) => widget.press(k);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: OmniSpace.md),
      child: Semantics(
        container: true,
        button: true,
        label: 'Touchpad. Swipe to move, tap for OK',
        onTap: () => key(RemoteLayout.ok),
        customSemanticsActions: {
          const CustomSemanticsAction(label: 'Up'): () => key(RemoteLayout.up),
          const CustomSemanticsAction(label: 'Down'): () =>
              key(RemoteLayout.down),
          const CustomSemanticsAction(label: 'Left'): () =>
              key(RemoteLayout.left),
          const CustomSemanticsAction(label: 'Right'): () =>
              key(RemoteLayout.right),
        },
        excludeSemantics: true,
        child: GestureDetector(
          key: const ValueKey('tv-touchpad'),
          behavior: HitTestBehavior.opaque,
          onTap: () => key(RemoteLayout.ok),
          onLongPress: () => widget.press(RemoteLayout.ok, long: true),
          // Its own drags win over the page's scroll: they are first in.
          onVerticalDragStart: _start,
          onVerticalDragUpdate: (d) =>
              _move(d.delta.dy, RemoteLayout.up, RemoteLayout.down),
          onVerticalDragEnd: (_) => _end(RemoteLayout.up, RemoteLayout.down),
          onHorizontalDragStart: _start,
          onHorizontalDragUpdate: (d) =>
              _move(d.delta.dx, RemoteLayout.left, RemoteLayout.right),
          onHorizontalDragEnd: (_) =>
              _end(RemoteLayout.left, RemoteLayout.right),
          child: Container(
            height: OmniDPad.large,
            decoration: BoxDecoration(
              color: palette.card,
              borderRadius: BorderRadius.circular(OmniRadii.card),
              border: Border.all(color: palette.line),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  TvIcons.touchpad,
                  size: OmniIconSize.box,
                  color: palette.muted,
                ),
                const SizedBox(height: OmniSpace.sm),
                Text(
                  'Swipe to move, tap for OK',
                  style: OmniText.body.copyWith(color: palette.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
