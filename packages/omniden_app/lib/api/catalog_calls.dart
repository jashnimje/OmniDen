import 'package:omniden_catalog/omniden_catalog.dart' show MakerCap, PinCap;

import 'engine_calls.dart' show Json;

/// The calls for the board catalogue, with their argument shapes, so a
/// change in shape is made here only. Each follows the engine's handler of
/// the same name in `catalog_commands.dart`, and `omni catalog` sends the
/// same.
abstract final class CatalogCalls {
  /// `{family?, simulate?, firmware?}`: every board, each as a summary.
  static const list = 'catalog.list';

  /// `{id}`: one board in full, by its id or an alias.
  static const board = 'catalog.board';

  /// `{board, target?, capability? | capabilities?, pin? | pins?, wifi?}`:
  /// whether a board, on a target, from the device running the engine,
  /// can do something. Each answer is `{ok, why?, layer?}`, with `layer`
  /// the one that said no: `board`, `target` or `device`.
  static const support = 'catalog.support';

  static Json listArgs({String? family, bool simulate = false}) => {
    'family': ?family,
    if (simulate) 'simulate': true,
  };

  static Json supportArgs(
    String board, {
    String? capability,
    int? pin,
    bool wifiOn = true,
  }) => {
    'board': board,
    'capability': ?capability,
    'pin': ?pin,
    if (!wifiOn) 'wifi': false,
  };

  /// Every maker capability of [board] on [target] in one call, the set a
  /// screen greys its controls from. With no [target], the board's and the
  /// device's answers.
  static Json screenArgs(String board, {String? target}) => {
    'board': board,
    'target': ?target,
    'capabilities': [for (final c in MakerCap.values) c.wire],
  };

  /// Every GPIO of [board], each with [caps], in one call: what a pin
  /// picker offers.
  static Json pinsArgs(String board, Iterable<PinCap> caps) => {
    'board': board,
    'pins': 'all',
    'capabilities': [for (final c in caps) c.wire],
  };
}

/// One answer from `catalog.support`.
class SupportAnswer {
  const SupportAnswer.yes() : ok = true, why = null, layer = null;

  SupportAnswer.fromJson(Map<Object?, Object?> j)
    : ok = j['ok'] == true,
      why = j['why'] as String?,
      layer = j['layer'] as String?;

  final bool ok;

  /// Why not, in one line, when not [ok].
  final String? why;

  /// The layer that said no: `board`, `target` or `device`, or `lesson`
  /// for a lesson's Build step.
  final String? layer;

  /// What a greyed control says, or null when it works.
  String? get whyNot => ok ? null : why ?? 'Not here.';
}

/// What a board can do on a target from this device: every maker
/// capability's answer. A capability the engine did not answer (an older
/// hub) counts as allowed, and the engine still refuses the command if it
/// cannot do it.
class SupportView {
  const SupportView(this.answers);

  SupportView.fromReply(Json reply)
    : answers = {
        for (final e in ((reply['support'] as Map?) ?? const {}).entries)
          if (e.value is Map)
            '${e.key}': SupportAnswer.fromJson(e.value as Map),
      };

  /// Nothing known, so nothing greyed.
  static const unknown = SupportView({});

  final Map<String, SupportAnswer> answers;

  SupportAnswer of(MakerCap cap) =>
      answers[cap.wire] ?? const SupportAnswer.yes();

  bool can(MakerCap cap) => of(cap).ok;

  /// Why [cap] is greyed, or null when it works.
  String? whyNot(MakerCap cap) => of(cap).whyNot;
}

/// What each GPIO of a board can do, from `catalog.support {pins: all}`.
class PinSupportView {
  const PinSupportView(this.pins);

  PinSupportView.fromReply(Json reply)
    : pins = {
        for (final e in ((reply['pins'] as Map?) ?? const {}).entries)
          int.parse('${e.key}'): {
            for (final c in (e.value as Map).entries)
              '${c.key}': SupportAnswer.fromJson(c.value as Map),
          },
      };

  static const unknown = PinSupportView({});

  final Map<int, Map<String, SupportAnswer>> pins;

  /// Why GPIO [gpio] cannot do [cap], or null when it can or nothing is
  /// known.
  String? whyNot(int gpio, PinCap cap) => pins[gpio]?[cap.wire]?.whyNot;
}
