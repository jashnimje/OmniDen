import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../api/engine_calls.dart';
import '../../state/house.dart' show houseInViewProvider;
import '../../state/providers.dart';
import '../automations/scenes.dart'
    show automationIconFor, openScenes, openSceneEditor, sceneIconFor;
import '../design/design.dart';
import '../fun/springy_press.dart';
import '../shell/shell.dart';
import 'home_extras.dart' show sceneRanWithUndo;

/// One thing Home runs with a tap: a scene, or an automation whose only
/// trigger is manual.
class RunItem {
  const RunItem({
    required this.id,
    required this.name,
    required this.icon,
    required this.isScene,
    this.color,
    this.waiting = false,
    this.devices,
  });

  final String id;
  final String name;
  final IconData icon;
  final bool isScene;

  /// How many devices a scene sets, for its tile's line. Null for an
  /// automation.
  final int? devices;
  final String? color;

  /// Waiting for review, so a tap opens the review instead.
  final bool waiting;
}

/// Home's Run section: every scene, then every automation that only runs
/// by hand. [summaries] is null while the automations load.
List<RunItem> runItems(List<Scene> scenes, List<AutomationSummary>? summaries) {
  final byId = {for (final a in summaries ?? const []) a.id: a};
  return [
    for (final s in scenes)
      if (s.id case final id?)
        RunItem(
          id: id,
          name: s.name,
          icon: sceneIconFor(s.icon),
          isScene: true,
          color: s.color ?? byId[id]?.color,
          waiting: byId[id]?.needsApproval ?? false,
          devices: sceneDeviceCount(s),
        ),
    for (final a in summaries ?? const <AutomationSummary>[])
      if (a.manualOnly && !a.isScene)
        RunItem(
          id: a.id,
          name: a.name,
          icon: automationIconFor(a),
          isScene: false,
          color: a.color,
          waiting: a.needsApproval,
        ),
  ];
}

/// How many devices [scene] sets: each `thing.action` names its device
/// before the dot, and one device set twice counts once.
int sceneDeviceCount(Scene scene) =>
    {for (final a in scene.actions) a.action.split('.').first}.length;

/// "2 devices", the line under a scene's name.
String sceneDevicesWords(int n) => switch (n) {
  0 => 'No devices yet',
  1 => '1 device',
  _ => '$n devices',
};

/// The scenes Surprise me picks from: the ones that run on a tap. Null
/// with fewer than two, when there is no surprise to have.
List<RunItem>? surpriseScenes(List<RunItem> items) {
  final scenes = [
    for (final i in items)
      if (i.isScene && !i.waiting) i,
  ];
  return scenes.length >= 2 ? scenes : null;
}

/// Home's Scenes: a 56 dp run button for every scene and manual
/// automation, then Surprise me with two scenes or more. "All" opens the
/// Scenes page. Each button is keyed by the house and what it runs, so the
/// last result of one house's button never shows on another's in the
/// same place. With nothing to run it is one row that says what a scene
/// is and opens the Scenes page, so Scenes can always be found from Home.
class RunSection extends ConsumerWidget {
  const RunSection({super.key, required this.items, this.loading = false});

  final List<RunItem> items;

  /// The scenes have not loaded yet, so an empty [items] is not "none".
  final bool loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final house = ref.watch(houseInViewProvider).value;
    final surprise = surpriseScenes(items);
    final tiles = <Widget>[
      for (final item in items)
        RunTile(key: ValueKey('run-tile-$house-${item.id}'), item: item),
      if (surprise != null)
        SurpriseTile(key: ValueKey('run-surprise-$house'), scenes: surprise),
    ];
    if (tiles.isEmpty) {
      if (loading) return const SizedBox.shrink();
      return OmniFlow(
        children: [
          OmniListGroup(
            key: const ValueKey('home-scenes-empty'),
            children: [
              OmniListRow(
                icon: OmniIcons.scene,
                title: 'Scenes',
                subtitle: 'Save how things are and run them with one tap',
                chevron: true,
                divider: false,
                onTap: () => openScenes(context),
              ),
            ],
          ),
        ],
      );
    }
    return OmniSection(
      key: const ValueKey('home-run'),
      title: 'Scenes',
      actionLabel: 'All',
      onAction: () => openScenes(context),
      children: [
        LayoutBuilder(
          builder: (context, box) => OmniTileGrid(
            columns: runColumns(context, box.maxWidth),
            children: tiles,
          ),
        ),
      ],
    );
  }
}

/// How many run buttons a row holds: the same as Home's tiles, so they
/// share one grid, but one at large text or when a button would be too
/// narrow for its name.
int runColumns(BuildContext context, double width) {
  final tiles = OmniWidth.of(context).tileColumns;
  if (runTextScale(context) > 1.3 || width / runTextScale(context) < 260) {
    return 1;
  }
  return tiles;
}

enum _RunState { idle, running, done, failed }

/// How much larger than normal the system draws text.
double runTextScale(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(OmniText.body.fontSize!) /
    OmniText.body.fontSize!;

/// [lines] at normal text sizes, more at large ones so nothing is cut.
int runLines(BuildContext context, int lines) =>
    runTextScale(context) >= 1.3 ? lines * 2 : lines;

/// A coloured tile: a tap runs it (a short progress, then a check or the
/// plain reason it failed), a long press opens it.
class RunTile extends ConsumerStatefulWidget {
  const RunTile({super.key, required this.item, this.pick});

  final RunItem item;

  /// Chooses what a tap runs, for Surprise me. A tile with it has nothing
  /// to open on a long press.
  final RunItem Function()? pick;

  /// How long the check stays before the tile reads as ready again.
  static const doneFor = Duration(seconds: 2);

  @override
  ConsumerState<RunTile> createState() => _RunTileState();
}

class _RunTileState extends ConsumerState<RunTile> {
  var _state = _RunState.idle;
  String? _error;
  Timer? _reset;

  /// What the last tap of Surprise me ran.
  String? _ran;

  RunItem get _item => widget.item;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _tap() async {
    if (_item.waiting) return _open(review: true);
    if (_state == _RunState.running) return;
    _reset?.cancel();
    setState(() {
      _state = _RunState.running;
      _error = null;
    });
    final target = widget.pick?.call() ?? _item;
    final api = ref.read(engineApiProvider);
    final scene = target.isScene ? await api.runSceneWithUndo(target.id) : null;
    final reply = scene == null
        ? await api.runAutomation(target.id)
        : scene.ok
        ? Reply.ok(scene.value!.runs)
        : Reply<List<RunRecord>>.failed(scene.failure!);
    if (!mounted) return;
    final error = _errorOf(reply);
    setState(() {
      _state = error == null ? _RunState.done : _RunState.failed;
      _error = error;
      _ran = widget.pick == null ? null : target.name;
    });
    // A scene that ran, even with a step that failed, can be put back to
    // how the steps that ran found it.
    if (target.isScene && scene?.value != null) {
      sceneRanWithUndo(
        containerOf(ref),
        target.id,
        error == null ? '${target.name} ran' : 'Ran ${target.name}, but $error',
        canUndo: scene!.value!.canUndo,
      );
    }
    if (error == null) {
      _reset = Timer(RunTile.doneFor, () {
        if (mounted) setState(() => _state = _RunState.idle);
      });
    }
  }

  /// Null when it ran, else the plain reason it did not.
  static String? _errorOf(Reply<List<RunRecord>> reply) {
    if (reply.failure case final f?) return f.message;
    final run = reply.value?.firstOrNull;
    if (run == null || run.ok) return null;
    final failed = run.steps.where((n) => n.error != null).firstOrNull;
    if (failed != null) {
      return failed.error!.isEmpty
          ? '${failed.label ?? 'A step'} did not work'
          : failed.error!;
    }
    return run.reason ?? 'It did not finish';
  }

  void _open({bool review = false}) {
    if (widget.pick != null) return;
    if (_item.isScene && !review) {
      unawaited(openSceneEditor(context, id: _item.id));
      return;
    }
    unawaited(
      ref
          .read(shellControllerProvider)
          .open(review ? ReviewLink(_item.id) : AutomationLink(_item.id)),
    );
  }

  String get _stateText => switch (_state) {
    _ when _item.waiting => 'Needs your review',
    _RunState.running => 'Running',
    _RunState.done => _ran == null ? 'Done' : 'Ran $_ran',
    _RunState.failed => _error ?? 'Did not run',
    _RunState.idle when widget.pick != null => 'A random scene',
    _RunState.idle =>
      _item.isScene ? sceneDevicesWords(_item.devices ?? 0) : 'Tap to run',
  };

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final palette = OmniPalette.of(context);
    final failed = _state == _RunState.failed;
    return Semantics(
      liveRegion: _state != _RunState.idle,
      child: KeyedSubtree(
        key: ValueKey(item.isScene ? 'scene-${item.id}' : 'run-${item.id}'),
        // A tile like a device's, so scenes sit on Home's grid with them.
        child: OmniTile(
          icon: item.icon,
          name: item.name,
          // More lines at large text, so a scene's name is never cut.
          nameLines: runLines(context, 2),
          state: _stateText,
          stateKey: ValueKey('run-state-${item.id}'),
          stateColor: failed
              ? palette.bad
              : item.waiting
              ? palette.warn
              : null,
          semanticLabel: '${item.name}, $_stateText',
          tapHint: item.waiting
              ? 'Opens its review'
              : widget.pick != null
              ? 'Runs one of your scenes at random'
              : 'Runs it',
          longPressHint: widget.pick == null ? 'Open it' : null,
          onTap: _tap,
          onLongPress: widget.pick == null ? _open : null,
          trailing: _state == _RunState.idle
              ? null
              : _Indicator(state: _state, id: item.id),
        ),
      ),
    );
  }
}

/// The tile's corner: a small spinner while it runs, a check after, a
/// warning when it failed.
class _Indicator extends StatelessWidget {
  const _Indicator({required this.state, required this.id});

  final _RunState state;
  final String id;

  @override
  Widget build(BuildContext context) => switch (state) {
    _RunState.running => SizedBox(
      key: ValueKey('run-busy-$id'),
      width: OmniIconSize.control,
      child: const OmniProgressBar(semanticLabel: 'Running'),
    ),
    _RunState.done => PoppingCheck(key: ValueKey('run-done-$id')),
    _RunState.failed => Icon(
      OmniIcons.error,
      key: ValueKey('run-failed-$id'),
      size: OmniIconSize.control,
      color: OmniPalette.of(context).bad,
    ),
    _RunState.idle => const SizedBox.shrink(),
  };
}

/// Runs one of [scenes] at random, never the same one twice in a row.
class SurpriseTile extends StatefulWidget {
  const SurpriseTile({super.key, required this.scenes, this.random});

  final List<RunItem> scenes;

  /// Fixes the picks, for tests.
  final Random? random;

  @override
  State<SurpriseTile> createState() => _SurpriseTileState();
}

class _SurpriseTileState extends State<SurpriseTile> {
  late final _random = widget.random ?? Random();
  String? _last;

  RunItem _pick() {
    final choices = [
      for (final s in widget.scenes)
        if (s.id != _last) s,
    ];
    final pick = choices[_random.nextInt(choices.length)];
    _last = pick.id;
    return pick;
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: const ValueKey('run-surprise'),
    child: RunTile(
      item: const RunItem(
        id: '_surprise',
        name: 'Surprise me',
        icon: Symbols.casino_rounded,
        isScene: true,
      ),
      pick: _pick,
    ),
  );
}
