/// "Can I do this here": every maker control answered at three layers and
/// intersected, so the app greys a control for the same reason the CLI
/// prints and an agent reads.
///
/// 1. The board: what its file in `boards/` says (`Catalog.boardLayer`).
/// 2. The target: what the place the program runs can do with it, for
///    `sim.chip`, `sim.interp`, and a real board or a probe as they are
///    declared.
/// 3. The device in hand: what the computer or phone running the engine
///    reaches, from `platform_parity.dart`.
library;

import 'dart:io' show Platform;

import 'package:omniden_catalog/omniden_catalog.dart';

import '../platform/platform_parity.dart';

/// The layer that answered no.
enum SupportLayer {
  board('board'),
  target('target'),
  device('device'),

  /// The lesson itself, for the Build step's answer: it has no program
  /// built for its board.
  lesson('lesson');

  const SupportLayer(this.wire);

  final String wire;
}

/// One capability's answer: yes, or no with the one line that says why and
/// the layer that said it.
class LayeredSupport {
  const LayeredSupport.yes() : ok = true, why = null, layer = null;
  const LayeredSupport.no(String this.why, SupportLayer this.layer)
    : ok = false;

  final bool ok;
  final String? why;
  final SupportLayer? layer;

  Map<String, Object?> toJson() => {
    'ok': ok,
    'why': ?why,
    'layer': ?layer?.wire,
  };

  @override
  String toString() => ok ? 'ok' : 'no (${layer!.wire}): $why';
}

/// What [target] can do with [cap], as the target is declared. A real
/// board and a probe answer their declared capabilities, though sessions
/// on them come later. Null when it can.
String? targetRefusal(TargetKind target, MakerCap cap) {
  final w = cap.words;
  switch (target) {
    case TargetKind.simChip || TargetKind.simInterp:
      final interp = target == TargetKind.simInterp;
      switch (cap) {
        case MakerCap.stepInstruction when interp:
          return 'The interpreter runs your source, not instructions. Step '
              'by ms.';
        case MakerCap.wifi || MakerCap.ble || MakerCap.mqtt || MakerCap.http
            when !interp:
          return 'The chip model has no radio. sim.interp runs a sketch that '
              'uses $w.';
        case MakerCap.dac || MakerCap.touch when !interp:
          return 'The chip model has no $w model.';
        case MakerCap.i2s || MakerCap.can:
          return 'The simulator has no $w model yet. Run it on the real '
              'board.';
        case MakerCap.build when interp:
          return 'The interpreter runs the sketch as it is, so it needs no '
              'build.';
        case MakerCap.flash:
          return 'Flashing writes a real board. Pick the board\'s port to '
              'flash it.';
        case MakerCap.debug:
          return 'The simulator has no debugger yet. A probe target debugs a '
              'real board.';
        default:
          return null;
      }
    case TargetKind.board:
      switch (cap) {
        case MakerCap.pause ||
            MakerCap.stepInstruction ||
            MakerCap.stepMs ||
            MakerCap.speed:
          return '$w needs the simulator. On the real board the program runs '
              'at full speed.';
        case MakerCap.inputPress ||
            MakerCap.inputToggle ||
            MakerCap.inputRange ||
            MakerCap.inputText:
          return 'On the real board, work the real part. The app works parts '
              'only in the simulator.';
        case MakerCap.debug:
          return 'Debugging a real board needs a debug probe. Pick a probe '
              'target.';
        default:
          return null;
      }
    case TargetKind.probe:
      switch (cap) {
        case MakerCap.stepMs || MakerCap.speed:
          return '$w needs the simulator. Under a probe the chip runs at its '
              'own speed.';
        case MakerCap.inputPress ||
            MakerCap.inputToggle ||
            MakerCap.inputRange ||
            MakerCap.inputText:
          return 'On the real board, work the real part. The app works parts '
              'only in the simulator.';
        default:
          return null;
      }
  }
}

/// The computer or phone running the engine, and what it can reach. Its
/// answers come from the platform parity table, so a platform gap is
/// written down once.
class DeviceInHand {
  const DeviceInHand(this.platform);

  /// The device this engine runs on.
  factory DeviceInHand.current() => DeviceInHand(
    AppPlatform.fromOperatingSystem(Platform.operatingSystem) ??
        AppPlatform.linux,
  );

  final AppPlatform platform;

  /// "This Mac", as a refusal starts.
  String get name => switch (platform) {
    AppPlatform.android => 'This Android device',
    AppPlatform.ios => 'This iPhone',
    AppPlatform.macos => 'This Mac',
    AppPlatform.windows => 'This Windows computer',
    AppPlatform.linux => 'This Linux computer',
  };

  /// What [cap] on [target] needs from this device, for [board]. Null when
  /// it has it, or when nothing on the device is needed.
  String? refusal(Board board, MakerCap cap, TargetKind? target) {
    final needs = _needs(board, cap, target);
    if (needs.isEmpty) return null;
    String? first;
    for (final need in needs) {
      final why = _refusal(need);
      if (why == null) return null;
      first ??= why;
    }
    return first;
  }

  /// The parity features [cap] needs, any one of which is enough.
  List<_Need> _needs(Board board, MakerCap cap, TargetKind? target) {
    switch (cap) {
      case MakerCap.flash:
        return {
          for (final m in board.omniFlash)
            m.method == 'uf2' ? _Need.drive : _Need.usbFlash,
        }.toList();
      case MakerCap.build:
        return const [_Need.compiler];
      case MakerCap.debug:
        return const [_Need.probe];
      default:
    }
    switch (target) {
      case TargetKind.simChip:
        return const [_Need.simulator];
      case TargetKind.simInterp:
        return const [_Need.interpreter];
      case TargetKind.board || TargetKind.probe:
        return switch (cap) {
          MakerCap.run => _needs(board, MakerCap.flash, target),
          MakerCap.reset || MakerCap.serialMonitor => const [_Need.usbSerial],
          MakerCap.pause || MakerCap.stepInstruction
              when target == TargetKind.probe =>
            const [_Need.probe],
          _ => const [],
        };
      case null:
        return const [];
    }
  }

  String? _refusal(_Need need) {
    final path = parityFeature(need.feature)[platform];
    final thing = need.thing;
    switch (path.kind) {
      case PathKind.native || PathKind.board:
        return null;
      case PathKind.hub:
        return '$name has no $thing of its own. ${need.viaHub}';
      case PathKind.blocked:
        return '$name has no $thing: ${path.rule}.';
      case PathKind.open:
        return '$name has no $thing yet.';
    }
  }
}

/// A thing a capability needs from the device, by the parity row that says
/// whether this platform has it.
enum _Need {
  usbSerial(
    'serial_monitor',
    'USB serial',
    'Plug the board into a hub computer, and use this app as its screen.',
  ),
  usbFlash(
    'board_flash',
    'USB serial',
    'Plug the board into a hub computer, and use this app as its screen.',
  ),
  drive(
    'pico_drive',
    'BOOTSEL drive writer',
    'Plug the board into a hub computer, and use this app as its screen.',
  ),
  compiler(
    'edit_compile',
    'compiler',
    'A hub computer builds it, with this app as its screen.',
  ),
  probe(
    'debug_probe',
    'debug probe support',
    'A hub computer drives the probe, with this app as its screen.',
  ),
  simulator('simulate', 'simulator', ''),
  interpreter('edit_interpret', 'interpreter', '');

  const _Need(this.feature, this.thing, this.viaHub);

  final String feature;
  final String thing;
  final String viaHub;
}

/// The three layers, intersected for one engine: the catalogue's boards,
/// the targets, and this engine's device.
class MakerSupport {
  MakerSupport({Catalog? catalog, DeviceInHand? device})
    : catalog = catalog ?? builtInCatalog,
      device = device ?? DeviceInHand.current();

  final Catalog catalog;
  final DeviceInHand device;

  /// Whether [cap] works for [board] on [target] from this device: the
  /// board first, then the target, then the device, with the reason from
  /// the first layer that says no. With no [target], the target layer is
  /// not asked, so the answer is the board's and the device's.
  LayeredSupport answer(String board, MakerCap cap, {TargetKind? target}) {
    final b = catalog.boardById(board);
    if (b == null) {
      return LayeredSupport.no(
        'There is no board called $board.',
        SupportLayer.board,
      );
    }
    final onBoard = catalog.boardLayer(b.id, cap, target: target);
    if (!onBoard.ok) return LayeredSupport.no(onBoard.why!, SupportLayer.board);
    if (target != null) {
      if (targetRefusal(target, cap) case final why?) {
        return LayeredSupport.no(why, SupportLayer.target);
      }
    }
    if (device.refusal(b, cap, target) case final why?) {
      return LayeredSupport.no(why, SupportLayer.device);
    }
    return const LayeredSupport.yes();
  }

  /// Every capability in [caps] (all of them by default), by wire name.
  Map<String, LayeredSupport> answers(
    String board, {
    TargetKind? target,
    Iterable<MakerCap>? caps,
  }) => {
    for (final c in caps ?? MakerCap.values)
      c.wire: answer(board, c, target: target),
  };

  /// What a session's controls can do, as `session.open` answers: each
  /// `{name, ok, why?, layer?}`.
  List<Map<String, Object?>> session(String board, TargetKind target) => [
    for (final c in MakerCap.session)
      {'name': c.wire, ...answer(board, c, target: target).toJson()},
  ];
}
