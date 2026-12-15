/// The engine commands the widgets and the system's device controls send,
/// on every platform. They show Home's Favourites unless a widget was
/// given its own list (`ids`).
class WidgetCalls {
  /// `{ids?, house?}`: each favourite's state in words, whether it is on,
  /// whether it can be switched now and whether the phone must be
  /// unlocked first.
  static const favouriteTiles = 'favourite.tiles';

  /// `{id, on?, unlocked?}`: switches one favourite. A lock or a door
  /// switches only with `unlocked: true`.
  static const favouriteToggle = 'favourite.toggle';

  static Map<String, Object?> tilesArgs({List<String>? ids}) => {
    'ids': ?ids,
  };

  static Map<String, Object?> toggleArgs(
    String id, {
    bool? on,
    bool unlocked = false,
  }) => {'id': id, 'on': ?on, if (unlocked) 'unlocked': true};
}
