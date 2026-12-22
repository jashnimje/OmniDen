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

  /// `{board, capability?, pin?, wifi?}`: whether a board or one of its
  /// pins can do something, each answer `{ok, why}`.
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
}
