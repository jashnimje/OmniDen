import 'engine_calls.dart' show Json;
import 'engine_client.dart';

/// The commands behind Home's row of kinds, its layout, a suggested
/// favourite, Look for them all again, scene Undo, drafts, the automations
/// offered after an add, putting a device in another's place, and the
/// devices found since setup. Each reply is the engine's, `ok` included.
class HomeViewCalls {
  const HomeViewCalls(this._client);

  final EngineClient _client;

  static const homeKinds = 'home.kinds';
  static const homeAllOff = 'home.allOff';
  static const homeLayout = 'home.layout';
  static const homeLayoutSet = 'home.layout.set';
  static const favouriteSuggestion = 'favourite.suggestion';
  static const favouriteSuggestionDismiss = 'favourite.suggestion.dismiss';
  static const deviceFindAll = 'device.findAll';
  static const sceneUndo = 'scene.undo';
  static const draftSave = 'automation.draft.save';
  static const draftList = 'automation.draft.list';
  static const draftRemove = 'automation.draft.remove';
  static const ideas = 'automation.ideas';
  static const replace = 'device.replace';
  static const replaceOffers = 'device.replace.offers';
  static const thingFound = 'thing.found';

  Future<Json> _call(String command, [Json args = const {}]) async {
    try {
      return await _client.call(command, args);
    } on Object {
      return const {
        'ok': false,
        'error': {'type': 'unreachable', 'message': 'Omni Den is not running'},
      };
    }
  }

  static List<Json> rows(Object? list) => [
    if (list is List)
      for (final r in list)
        if (r is Map) Map<String, Object?>.from(r),
  ];

  Future<Json> kinds() => _call(homeKinds);
  Future<Json> allLightsOff() => _call(homeAllOff, {'kind': 'lights'});
  Future<Json> layout() => _call(homeLayout);
  Future<Json> setLayout({List<String>? sections, List<String>? wide}) =>
      _call(homeLayoutSet, {'sections': ?sections, 'wide': ?wide});
  Future<Json> suggestion() => _call(favouriteSuggestion);
  Future<Json> dismissSuggestion(String id) =>
      _call(favouriteSuggestionDismiss, {'id': id});
  Future<Json> findAll() => _call(deviceFindAll);
  Future<Json> undoScene(String id) => _call(sceneUndo, {'id': id});
  Future<Json> saveDraft(
    Json spec, {
    String form = 'rule',
    String? id,
    String? editing,
  }) => _call(draftSave, {
    'spec': spec,
    'form': form,
    'id': ?id,
    'editing': ?editing,
  });
  Future<Json> drafts() => _call(draftList);
  Future<Json> removeDraft(String id) => _call(draftRemove, {'id': id});
  Future<Json> ideasFor(String device) => _call(ideas, {'device': device});
  Future<Json> replaceDevice(String from, String to, {bool dryRun = false}) =>
      _call(replace, {'from': from, 'to': to, if (dryRun) 'dryRun': true});
  Future<Json> standInOffers(String id) => _call(replaceOffers, {'id': id});
  Future<Json> found({bool scan = false}) =>
      _call(thingFound, {if (scan) 'scan': true});
}
