import 'engine_calls.dart' show Json;

/// Recently removed of every kind, and the removals that keep what they
/// remove so their Undo can put it back (Decision 7 of
/// docs/design/ui-system-design.md), with a device's own alert choice.
class RemovedCalls {
  /// `{house?, kind?}`: every removed thing that can be put back, newest
  /// first, automations too: `{kind, id, name, removedAt, keptUntil, undo}`.
  static const list = 'removed.list';

  /// `{kind, id}`: puts one back with what used it.
  static const restore = 'removed.restore';

  /// `{id, pin}`: takes one named pin off a board.
  static const pinRemove = 'board.pin.remove';

  /// `{id}`: takes the circle on the map off a place.
  static const areaRemove = 'zone.area.remove';

  /// `{id, offline?, minutes?}`: whether device [id] alerts when it stops
  /// answering, and after how long; null follows the house.
  static const alertsDevice = 'alerts.device';

  /// The kinds a remove reply or a removed row can name.
  static const kinds = {
    'automation',
    'scene',
    'link',
    'room',
    'pin',
    'area',
    'value',
    'movingScene',
    'template',
    'webhook',
    'broker',
  };
}

/// What puts a removed thing back: the command and args a remove reply's
/// `undo` (or a removed row's) carries.
typedef UndoCall = ({String command, Json args});

/// The Undo [reply] carries, or null when what it removed is not kept.
UndoCall? undoOf(Json reply) {
  final undo = reply['undo'];
  if (undo is! Map || undo['command'] is! String) return null;
  final args = undo['args'];
  return (
    command: undo['command'] as String,
    args: args is Map ? Map<String, Object?>.from(args) : const {},
  );
}
