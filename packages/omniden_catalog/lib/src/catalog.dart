import 'dart:io';

import 'built_in_catalog.g.dart';
import 'model.dart';
import 'parse.dart';
import 'vocab.dart';

/// Whether a board can do something, and the one line that says why not.
class Support {
  const Support.yes() : ok = true, why = null;
  const Support.no(String this.why) : ok = false;

  final bool ok;

  /// Null when [ok].
  final String? why;

  Map<String, Object?> toJson() => {'ok': ok, 'why': ?why};

  @override
  String toString() => ok ? 'ok' : 'no: $why';
}

/// Every board, read from its file and checked.
class Catalog {
  Catalog._(this.boards, this._byName);

  /// Reads board file sources keyed by file name, as `tool/embed_catalog.dart`
  /// embeds them. Throws a [CatalogException] on the first broken rule.
  factory Catalog.parse(Map<String, String> sources) {
    final resolved = resolveInheritance(readSources(sources));
    final boards = [
      for (final MapEntry(key: file, value: map) in resolved.entries)
        parseBoard(file, map),
    ]..sort((a, b) => a.id.compareTo(b.id));
    final byName = <String, Board>{};
    for (final b in boards) {
      byName[b.id] = b;
    }
    for (final b in boards) {
      for (final alias in b.aliases) {
        if (byName[alias] case final other?) {
          throw CatalogException(
            b.file,
            'alias $alias is already ${other.id == alias ? 'a board id' : 'an alias of ${other.id}'}',
          );
        }
        byName[alias] = b;
      }
    }
    for (final b in boards) {
      final profile = b.firmware.profile;
      if (profile != null) {
        final owner = byName[profile];
        if (owner == null ||
            owner.id != profile ||
            owner.firmware.profile != profile) {
          throw CatalogException(
            b.file,
            'firmware.profile is $profile, so a board $profile with that profile must exist',
          );
        }
      }
      for (final v in b.module?.variants ?? const <ModuleVariant>[]) {
        if (v.board != null && !byName.containsKey(v.board)) {
          throw CatalogException(
            b.file,
            'module variant ${v.id} names board ${v.board}, which does not exist',
          );
        }
      }
    }
    return Catalog._(List.unmodifiable(boards), byName);
  }

  /// Reads every `*.board.yaml` in [dir].
  factory Catalog.load(Directory dir) => Catalog.parse(boardSources(dir));

  /// Every board, by id.
  final List<Board> boards;
  final Map<String, Board> _byName;

  /// The board with [id] or the alias [id], or null.
  Board? boardById(String id) => _byName[id];

  /// The board with [id] or the alias [id]. Throws when there is none.
  Board board(String id) =>
      _byName[id] ?? (throw ArgumentError.value(id, 'id', 'is no board'));

  /// The board ids and aliases, each with the id it stands for.
  Map<String, String> get names => {
    for (final e in _byName.entries) e.key: e.value.id,
  };

  /// The boards whose firmware profile is [profile], the profile's own
  /// board first.
  List<Board> firmwareBoards(String profile) =>
      [
        for (final b in boards)
          if (b.firmware.profile == profile) b,
      ]..sort(
        (a, b) => (a.id == profile ? 0 : 1).compareTo(b.id == profile ? 0 : 1),
      );

  /// The firmware profiles, each with the board it is generated from.
  Map<String, Board> get firmwareProfiles => {
    for (final b in boards)
      if (b.firmware.profile == b.id) b.id: b,
  };

  /// Whether [boardId] has [capability]: a board capability (`wifi`,
  /// `dac`), `omni_firmware`, `simulate` or `flash`, or with [pin] a pin
  /// capability (`analog`, `pwm`, `analog_no_wifi`). [wifiOn] says whether
  /// an analog reading must work while Wi-Fi is up.
  Support support(
    String boardId,
    String capability, {
    int? pin,
    bool wifiOn = true,
  }) {
    final b = boardById(boardId);
    if (b == null) return Support.no('There is no board called $boardId.');
    return pin == null
        ? _boardSupport(b, capability)
        : _pinSupport(b, capability, pin, wifiOn);
  }

  Support _boardSupport(Board b, String capability) {
    switch (capability) {
      case 'omni_firmware':
        return b.firmware.supported
            ? const Support.yes()
            : Support.no(b.firmware.why!);
      case 'simulate':
        return b.simulate.paths.isNotEmpty
            ? const Support.yes()
            : Support.no(b.simulate.why!);
      case 'flash':
        return _flashSupport(b);
    }
    final cap = BoardCap.parse(capability);
    if (cap == null) {
      return PinCap.parse(capability) != null || capability == 'analog_no_wifi'
          ? Support.no('$capability is a pin capability, so name the pin.')
          : Support.no('There is no capability called $capability.');
    }
    return b.has(cap)
        ? const Support.yes()
        : Support.no('The ${b.name} has no ${cap.words}.');
  }

  /// Whether the board [boardId] can do [cap] on [target]: what the board
  /// file says, the first of the three layers `catalog.support`
  /// intersects. A simulator target needs the board's path to it ready.
  /// With no [target], a control that needs the simulator asks for any
  /// ready path, and running asks for a path or a flasher.
  Support boardLayer(String boardId, MakerCap cap, {TargetKind? target}) {
    final b = boardById(boardId);
    if (b == null) return Support.no('There is no board called $boardId.');
    final path = target?.path;
    final simulated = b.simulate.ready.isNotEmpty;
    if (path != null && cap.step != MakerStep.toolchain) {
      if (!b.simulate.has(path)) {
        return Support.no(
          path == SimPath.chip
              ? 'The ${b.name} has no chip model yet, so sim.chip cannot run it.'
              : 'The interpreter has no facts for the ${b.name} yet, so '
                    'sim.interp cannot run it.',
        );
      }
    }
    String notSimulated() =>
        b.simulate.why ?? 'The ${b.name} does not run in the simulator yet.';
    switch (cap) {
      case MakerCap.run:
        if (target == TargetKind.board) return _flashSupport(b);
        if (target == TargetKind.probe) return _debugSupport(b);
        if (target == null && !simulated && b.omniFlash.isEmpty) {
          return Support.no(notSimulated());
        }
        return const Support.yes();
      case MakerCap.pause ||
          MakerCap.stepInstruction ||
          MakerCap.stepMs ||
          MakerCap.reset ||
          MakerCap.speed ||
          MakerCap.inputPress ||
          MakerCap.inputToggle ||
          MakerCap.inputRange ||
          MakerCap.inputText:
        return target == null && !simulated
            ? Support.no(notSimulated())
            : const Support.yes();
      case MakerCap.serial || MakerCap.serialMonitor:
        return b.has(BoardCap.uart) || b.has(BoardCap.usbNative)
            ? const Support.yes()
            : Support.no('The ${b.name} has no serial port.');
      case MakerCap.mqtt || MakerCap.http:
        return b.has(BoardCap.wifi) || b.has(BoardCap.ethernet)
            ? const Support.yes()
            : Support.no(
                '${cap.words} needs Wi-Fi or Ethernet, and the ${b.name} has '
                'neither.',
              );
      case MakerCap.build:
        return b.toolchains.arduino != null
            ? const Support.yes()
            : Support.no(
                'Omni Den builds with an Arduino core, and the ${b.name} has '
                'none.',
              );
      case MakerCap.flash:
        return _flashSupport(b);
      case MakerCap.debug:
        return _debugSupport(b);
      default:
        final need = cap.board!;
        return b.has(need)
            ? const Support.yes()
            : Support.no('The ${b.name} has no ${need.words}.');
    }
  }

  Support _flashSupport(Board b) {
    if (b.omniFlash.isNotEmpty) return const Support.yes();
    final methods = {for (final m in b.flash.methods) m.method};
    if (methods.isEmpty) {
      return Support.no('Omni Den has no way to flash the ${b.name} yet.');
    }
    return Support.no(
      'The ${b.name} is flashed with ${methods.join(' or ')}, which Omni Den '
      'has no flasher for yet.',
    );
  }

  Support _debugSupport(Board b) => b.debug.swd != null || b.debug.jtag != null
      ? const Support.yes()
      : Support.no('The ${b.name} has no SWD or JTAG debug port.');

  Support _pinSupport(Board b, String capability, int gpio, bool wifiOn) {
    final pin = b.pin(gpio);
    if (pin == null) return Support.no('The ${b.name} has no GPIO $gpio.');
    if (capability == 'analog_no_wifi') {
      return b.analogNoWifi(gpio)
          ? const Support.yes()
          : Support.no(
              'GPIO $gpio on the ${b.name} is not an analog pin that Wi-Fi blocks.',
            );
    }
    final cap = PinCap.parse(capability);
    if (cap == null) {
      return BoardCap.parse(capability) != null
          ? Support.no(
              '$capability is a board capability, so leave out the pin.',
            )
          : Support.no('There is no capability called $capability.');
    }
    if (pin.kept && !PinCap.kept.contains(cap)) {
      return Support.no(
        'GPIO $gpio on the ${b.name} is kept for the board${pin.why == null ? '' : ': ${pin.why}'}.',
      );
    }
    if (!pin.has(cap)) {
      return Support.no(
        'GPIO $gpio on the ${b.name} has no ${cap.wire.replaceAll('_', ' ')}.',
      );
    }
    if (cap == PinCap.analog && !b.readsAnalog(gpio, wifiOn: wifiOn)) {
      final unit = pin.adcUnit;
      return b.adcState(gpio) == AdcUnitState.unusable
          ? Support.no(
              'GPIO $gpio is on ADC$unit, which the chip\'s errata say not to use.',
            )
          : Support.no(
              'GPIO $gpio is on ADC$unit, which reads only while Wi-Fi is off.',
            );
    }
    return const Support.yes();
  }

  /// The GPIOs of [boardId] with [cap], lowest first. Pins the board keeps
  /// for itself are left out unless [cap] is what keeps them. With
  /// [wifiOn], an analog pin counts only when it reads with Wi-Fi up.
  List<int> pinsWith(String boardId, PinCap cap, {bool wifiOn = false}) {
    final b = board(boardId);
    return [
      for (final g in b.pinsWith(cap))
        if (PinCap.kept.contains(cap) || !b.pins[g]!.kept)
          if (cap != PinCap.analog || b.readsAnalog(g, wifiOn: wifiOn)) g,
    ];
  }
}

/// The board file sources in [dir], keyed by file name.
Map<String, String> boardSources(Directory dir) {
  final files =
      dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith(boardFileSuffix))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  return {for (final f in files) f.uri.pathSegments.last: f.readAsStringSync()};
}

/// The boards built into this package from the repo's `boards/`.
final Catalog builtInCatalog = Catalog.parse(builtInBoardSources);
