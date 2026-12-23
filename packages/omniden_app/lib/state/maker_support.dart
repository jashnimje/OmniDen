import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omniden_catalog/omniden_catalog.dart' show PinCap;

import '../api/catalog_calls.dart';
import 'providers.dart';

/// A board and the target a screen asks about. A null target asks the
/// board and the device only, as a flash button does before a port is
/// picked.
typedef SupportKey = ({String board, String? target});

/// What a board can do on a target from the device running the engine, as
/// the engine answers `catalog.support`: one call per board and target,
/// kept while the engine stays the same, so screens do not ask again.
final makerSupportProvider = FutureProvider.family<SupportView, SupportKey>((
  ref,
  key,
) async {
  final r = await ref
      .watch(engineClientProvider)
      .call(
        CatalogCalls.support,
        CatalogCalls.screenArgs(key.board, target: key.target),
      );
  return r['ok'] == true ? SupportView.fromReply(r) : SupportView.unknown;
});

/// The pin capabilities a pin picker shows for each pin.
const pickerPinCaps = [
  PinCap.digital,
  PinCap.analog,
  PinCap.pwm,
  PinCap.touch,
  PinCap.dac,
];

/// What each GPIO of a board can do, one call per board.
final pinSupportProvider = FutureProvider.family<PinSupportView, String>((
  ref,
  board,
) async {
  final r = await ref
      .watch(engineClientProvider)
      .call(CatalogCalls.support, CatalogCalls.pinsArgs(board, pickerPinCaps));
  return r['ok'] == true ? PinSupportView.fromReply(r) : PinSupportView.unknown;
});

/// The answer for [key] once it has come, or nothing greyed until then.
SupportView supportOf(WidgetRef ref, SupportKey key) =>
    ref.watch(makerSupportProvider(key)).value ?? SupportView.unknown;
