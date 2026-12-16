import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/engine_calls.dart';
import '../../state/device_features.dart';
import '../../state/providers.dart';
import '../../state/recents.dart';
import '../automations/automations.dart';
import '../design/automation_look.dart' show AutomationBadge;
import '../design/design.dart';
import '../devices/capability_control.dart' show isHighRiskCapability;
import '../devices/device_text.dart';
import '../devices/open_device.dart';
import '../settings/settings_screen.dart';
import '../shell/shell.dart';
import 'home_data.dart';

import 'package:material_symbols_icons/symbols.dart';

import '../../tools/samples/sample_index.dart' show Sample;
import '../add/add_sensor_page.dart';
import '../boards/pin_parts.dart';
import '../help/screen_help.dart';
import '../tools/tool_providers.dart' show samplesProvider;
import 'tile_look.dart' show phoneLine;

/// 1.3: one box for search and commands. Before anything is typed it shows
/// the recent searches (with Clear), the devices and scenes opened lately,
/// then suggestions. As the user types, the engine's reading of the line
/// comes first ("Do it"), then the things, automations and settings whose
/// names match, then suggestions. Enter runs the top result and says what
/// happened. A search that was run or led somewhere is kept as recent.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  /// How long typing pauses before the line is read.
  static const settle = Duration(milliseconds: 700);

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _field = TextEditingController();
  Timer? _debounce;
  Json? _reading;
  String? _readFor;
  String? _summary;

  /// Enter was pressed on the line read last, so a line the engine did not
  /// understand says so. While typing only a runnable reading shows.
  var _asked = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _changed(String text) {
    setState(() {
      _summary = null;
      _asked = false;
    });
    _debounce?.cancel();
    if (text.trim().isEmpty) {
      setState(() => _reading = null);
      return;
    }
    _debounce = Timer(SearchScreen.settle, () => _interpret(text));
  }

  Future<Json?> _interpret(String text) async {
    final Json reply;
    try {
      reply = await ref.read(engineClientProvider).call(
        EngineCalls.commandInterpret,
        {'text': text},
      );
    } on Object {
      return null;
    }
    if (!mounted || reply['ok'] != true) return null;
    if (_field.text == text) {
      setState(() {
        _reading = reply;
        _readFor = text;
      });
    }
    return reply;
  }

  /// Keeps what is typed as a recent search, when a result is opened or
  /// the line is run.
  void _remember() {
    final text = _field.text.trim();
    if (text.isNotEmpty) {
      unawaited(ref.read(recentsProvider.notifier).searched(text));
    }
  }

  void _openScene(BuildContext context, String id) {
    noteOpened(context, RecentKind.scene, id);
    unawaited(openSceneEditor(context, id: id));
  }

  Future<void> _submit(String text) async {
    if (text.trim().isEmpty) return;
    _debounce?.cancel();
    _remember();
    final read = _readFor == text && _reading != null
        ? _reading!
        : await _interpret(text);
    if (read == null || !mounted) return;
    if (read['kind'] == 'ask') {
      // The Do it card says what the engine made of it.
      setState(() {
        _reading = read;
        _readFor = text;
        _summary = null;
        _asked = true;
      });
      return;
    }
    final command = read['command'] as String;
    final args = Map<String, Object?>.from(read['args'] as Map);
    if (!await _mayRun(command, args)) return;
    if (!mounted) return;
    final result = await callEngine(ref, command, args);
    if (!mounted) return;
    if (command == 'flow.run' && result['ok'] == true) {
      showMessage(runSummary(read['summary'], result));
    }
    // Approval came after the list was read: the review opens all the same.
    if (command == 'flow.run' &&
        (result['error'] as Map?)?['type'] == 'needs_user' &&
        args['id'] is String) {
      _review(args['id'] as String);
    }
    setState(
      () => _summary = result['ok'] == true ? '${read['summary']}' : null,
    );
    if (result['ok'] == true) {
      _field.clear();
      setState(() => _reading = null);
    }
  }

  /// Whether [command] may go: an automation waiting for approval opens
  /// its review instead of running, and a step that runs a command on a
  /// computer asks first, as its control on the device's page does.
  Future<bool> _mayRun(String command, Json args) async {
    final id = args['id'];
    if (command == 'flow.run' && id is String) {
      final automations = ref.read(summariesProvider).value ?? const [];
      final a = automations.where((a) => a.id == id).firstOrNull;
      if (a != null && a.needsApproval) {
        showMessage('${a.name} waits for your approval. Review it first');
        _review(id);
        return false;
      }
    }
    if (command == 'device.invoke' && id is String) {
      final device = [
        for (final j in ref.read(devicesProvider).value ?? const <Json>[])
          DeviceView(j),
      ].where((d) => d.id == id).firstOrNull;
      final cap = device?.capabilities
          .where((c) => c['id'] == args['capability'])
          .firstOrNull;
      if (device != null && cap != null && isHighRiskCapability(cap)) {
        return confirm(
          context,
          title: 'Run ${cap['label'] ?? cap['id']}?',
          body:
              'This runs a command on ${device.json['host']} '
              '(${device.name}).',
          action: 'Run',
        );
      }
    }
    return true;
  }

  void _review(String id) {
    _remember();
    unawaited(ref.read(shellControllerProvider).open(ReviewLink(id)));
  }

  /// The engine explains a line it half understood. Its generic answer
  /// is for an AI the app does not have, so it gets examples instead.
  static String _askText(Json read) {
    final summary = read['summary'];
    return summary is String && summary != 'Ask the architect'
        ? summary
        : 'Nothing to do for that. Try a device and what to do, like '
              '"desk lamp 50%" or "tv off", or "run" and an automation.';
  }

  void _fill(String text) {
    _field.text = text;
    _field.selection = TextSelection.collapsed(offset: text.length);
    _changed(text);
  }

  @override
  Widget build(BuildContext context) {
    final query = _field.text.trim().toLowerCase();
    final drivers = ref.watch(driversProvider).value ?? const {};
    final devices = [
      for (final j in ref.watch(devicesProvider).value ?? const <Json>[])
        DeviceView(j),
    ];
    final automations = ref.watch(summariesProvider).value ?? const [];
    final things = query.isEmpty
        ? const <DeviceView>[]
        : _byHits(
            devices,
            (d) => _hits(query, [d.name, ?d.room].join(' ')),
          ).take(6).toList();
    final matching = query.isEmpty
        ? const <AutomationSummary>[]
        : _byHits(
            automations,
            (a) => _hits(
              query,
              [a.name, for (final p in a.sentence) p.text].join(' '),
            ),
          ).take(5).toList();
    // Scenes are automations, not settings: the scenes whose names match,
    // and the Scenes page itself, list under Automations.
    final scenes = query.isEmpty
        ? const <Scene>[]
        : _byHits([
            for (final s in ref.watch(scenesProvider).value ?? const [])
              if (s.id != null) s,
          ], (s) => _hits(query, s.name)).take(5).toList();
    // Each place under the heading of where it sits ("Settings, Your
    // home"), in the order Settings shows them.
    final places = settingsPlacesFor(ref.watch(deviceFeaturesProvider));
    final placesBySection = <String, List<SettingsPlace>>{
      if (query.isNotEmpty)
        for (final section in {for (final p in places) p.section})
          section: [
            for (final p in places)
              if (p.section == section && p.matches(query)) p,
          ],
    }..removeWhere((_, places) => places.isEmpty);
    final automationPlaces =
        placesBySection.remove(_automationsHeading) ?? const [];
    final samples = query.isEmpty
        ? const <Sample>[]
        : [
            for (final s
                in ref.watch(samplesProvider).value ?? const <Sample>[])
              if (s.matches(query)) s,
          ].take(5).toList();
    final parts = query.isEmpty ? const <PinPart>[] : partsMatching(query);
    final topics = query.isEmpty
        ? const <HelpTopic>[]
        : helpTopicsMatching(query).take(4).toList();
    final suggestions = _suggestions(devices, automations, drivers);
    final recents = query.isEmpty
        ? ref.watch(recentsProvider).value ?? const Recents()
        : const Recents();
    final allScenes = ref.watch(scenesProvider).value ?? const <Scene>[];
    // Only what is still here: a removed device or scene drops out.
    final opened = <Widget>[
      for (final o in recents.opened)
        ?_openedRow(context, o, devices, allScenes, drivers),
    ];
    // A reading of what was typed before is not shown for what is typed
    // now, when the new text could not be read.
    final reading = _readFor == _field.text ? _reading : null;
    final runnable = reading != null && reading['kind'] != 'ask';
    final showReading = runnable || (reading != null && _asked);
    final target = runnable && reading['args'] is Map
        ? devices
              .where((d) => d.id == (reading['args'] as Map)['id'])
              .firstOrNull
        : null;
    final nothing =
        query.isNotEmpty &&
        !showReading &&
        things.isEmpty &&
        matching.isEmpty &&
        scenes.isEmpty &&
        automationPlaces.isEmpty &&
        placesBySection.isEmpty &&
        samples.isEmpty &&
        parts.isEmpty &&
        topics.isEmpty;
    return ListPage(
      key: const ValueKey('search-list'),
      title: 'Search',
      search: OmniSearchField(
        fieldKey: const ValueKey('command-bar'),
        controller: _field,
        autofocus: true,
        onChanged: _changed,
        onSubmitted: _submit,
        hint: 'Search, or say what to do: desk lamp 50',
      ),
      children: (context) => [
        if (recents.searches.isNotEmpty)
          OmniSection(
            key: const ValueKey('search-recent'),
            title: 'Recent searches',
            actionLabel: 'Clear',
            onAction: () => ref.read(recentsProvider.notifier).clearSearches(),
            children: [
              OmniChipRow.wraps(
                children: [
                  for (final r in recents.searches)
                    OmniFilterChip(
                      key: ValueKey('recent-search-$r'),
                      label: r,
                      onTap: () => _fill(r),
                    ),
                ],
              ),
            ],
          ),
        if (opened.isNotEmpty)
          OmniSection(
            key: const ValueKey('search-opened'),
            title: 'Recently opened',
            children: [OmniListGroup.collection(children: opened)],
          ),
        if (_summary != null)
          OmniBanner.info(_summary!, key: const ValueKey('command-summary')),
        if (showReading)
          OmniSection(
            title: 'Do it',
            children: [
              OmniCard(
                key: const ValueKey('search-do-it'),
                highlighted: runnable,
                title: runnable ? '${reading['summary']}' : _askText(reading),
                trailing: runnable
                    ? Icon(
                        OmniIcons.enter,
                        size: OmniIconSize.control,
                        color: OmniPalette.of(context).muted,
                        semanticLabel: 'Press enter to run',
                      )
                    : null,
                onTap: runnable ? () => _submit(_field.text) : null,
                child: target == null
                    ? null
                    : Text(
                        [
                          shortDriverName(
                            drivers[target.driver],
                            target.driver,
                          ),
                          ?target.room,
                        ].join(' · '),
                        style: OmniText.captionOf(context),
                      ),
              ),
            ],
          ),
        if (things.isNotEmpty)
          _section('Devices, places and tags', [
            for (final d in things)
              OmniListRow(
                key: ValueKey('search-thing-${d.id}'),
                icon: iconOf(d, drivers),
                title: d.name,
                subtitle: kindOf(d) == DeviceKind.phone
                    ? phoneLine(d)
                    : stateLine(d),
                chevron: true,
                onTap: () {
                  _remember();
                  unawaited(openDevice(context, d.id));
                },
              ),
          ]),
        if (matching.isNotEmpty ||
            scenes.isNotEmpty ||
            automationPlaces.isNotEmpty)
          _section(_automationsHeading, [
            for (final p in automationPlaces) _placeRow(context, p),
            for (final a in matching)
              OmniListRow(
                key: ValueKey('search-automation-${a.id}'),
                // The automation's own look, as on its card.
                leading: AutomationBadge(
                  icon: automationIconFor(a),
                  color: a.color,
                  size: OmniIconSize.box,
                ),
                title: a.name,
                subtitle: sentenceText(a.sentence),
                chevron: true,
                onTap: () {
                  _remember();
                  unawaited(
                    ref
                        .read(shellControllerProvider)
                        .open(AutomationLink(a.id)),
                  );
                },
              ),
            for (final sc in scenes)
              OmniListRow(
                key: ValueKey('search-scene-${sc.id}'),
                icon: sceneIconFor(sc.icon),
                title: sc.name,
                subtitle: 'Scene',
                chevron: true,
                onTap: () {
                  _remember();
                  _openScene(context, sc.id!);
                },
              ),
          ]),
        for (final MapEntry(key: section, value: places)
            in placesBySection.entries)
          _section(section, [for (final p in places) _placeRow(context, p)]),
        if (parts.isNotEmpty)
          _section('Parts for a board', [
            for (final part in parts)
              OmniListRow(
                key: ValueKey('search-part-${part.name}'),
                icon: part.icon,
                title: part.label,
                subtitle: part.detail,
                chevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AddSensorPage(part: part),
                  ),
                ),
              ),
          ]),
        if (samples.isNotEmpty)
          _section('Sample programs', [
            for (final sample in samples)
              OmniListRow(
                key: ValueKey('search-sample-${sample.id}'),
                icon: OmniIcons.board,
                title: sample.title,
                subtitle: sample.summary,
                chevron: true,
                onTap: () => ref
                    .read(shellControllerProvider)
                    .open(SampleLink(sample.id)),
              ),
          ]),
        if (topics.isNotEmpty)
          _section('Help', [
            for (final t in topics)
              OmniListRow(
                key: ValueKey('search-help-${t.screen.name}-${t.heading}'),
                icon: Symbols.help_rounded,
                title: t.heading,
                subtitle: t.title,
                chevron: true,
                onTap: () => showScreenHelp(context, t.screen),
              ),
          ]),
        if (nothing)
          OmniEmptyState(
            key: const ValueKey('search-none'),
            icon: OmniIcons.search,
            title: 'No results for "${_field.text.trim()}"',
            message:
                'Try a device, a room, an automation, or what you want to '
                'do, like "terminal" or "backup".',
            compact: true,
          ),
        // No commands to try under no results, so a search that found
        // nothing is not answered with something unrelated. With nothing
        // that answers to try, there is no heading either.
        if (!nothing && suggestions.isNotEmpty)
          OmniSection(
            title: 'Try',
            children: [
              OmniChipRow.wraps(
                children: [
                  for (final s in suggestions)
                    OmniFilterChip(
                      key: ValueKey('try-$s'),
                      label: s,
                      onTap: () => _fill(s),
                    ),
                ],
              ),
            ],
          ),
      ],
    );
  }

  /// The row of a thing opened lately, or null when it is gone.
  Widget? _openedRow(
    BuildContext context,
    RecentItem o,
    List<DeviceView> devices,
    List<Scene> scenes,
    Map<String, Json> drivers,
  ) {
    switch (o.kind) {
      case RecentKind.device:
        final d = devices.where((d) => d.id == o.id).firstOrNull;
        if (d == null) return null;
        return OmniListRow(
          key: ValueKey('recent-device-${d.id}'),
          icon: iconOf(d, drivers),
          title: d.name,
          subtitle: kindOf(d) == DeviceKind.phone ? phoneLine(d) : stateLine(d),
          chevron: true,
          onTap: () => openDevice(context, d.id),
        );
      case RecentKind.scene:
        final sc = scenes.where((sc) => sc.id == o.id).firstOrNull;
        if (sc == null) return null;
        return OmniListRow(
          key: ValueKey('recent-scene-${sc.id}'),
          icon: sceneIconFor(sc.icon),
          title: sc.name,
          subtitle: 'Scene',
          chevron: true,
          onTap: () => _openScene(context, o.id),
        );
    }
  }

  /// A section of results: its heading over one plain collection.
  Widget _section(String title, List<Widget> rows) => OmniSection(
    title: title,
    children: [OmniListGroup.collection(children: rows)],
  );

  Widget _placeRow(BuildContext context, SettingsPlace p) => OmniListRow(
    key: ValueKey('search-place-${p.title}'),
    icon: p.icon,
    title: p.title,
    chevron: true,
    onTap: () {
      _remember();
      p.open(context, ref);
    },
  );

  /// The quick commands the command bar documents (`<device> 50%`,
  /// `<device> off`, `run <automation>`), made from the user's own lights,
  /// plugs and automations, so each one works here and reads plainly.
  static List<String> _suggestions(
    List<DeviceView> devices,
    List<AutomationSummary> automations,
    Map<String, Json> drivers,
  ) {
    String? category(DeviceView d) =>
        (d.json['category'] ?? drivers[d.driver]?['category']) as String?;
    final light = devices
        .where(
          (d) =>
              category(d) == 'lighting' &&
              d.capabilityOf('level') != null &&
              d.online,
        )
        .firstOrNull;
    final plug = devices
        .where((d) => category(d) == 'power' && d.hasPower && d.online)
        .firstOrNull;
    final run = automations.where((a) => a.enabled && a.approved).firstOrNull;
    // In sentence case, with each name as the user wrote it.
    String sentence(String s) =>
        s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
    return [
      if (light != null) sentence('${light.name} 50%'),
      if (plug != null) sentence('${plug.name} off'),
      if (run != null) 'Run ${run.name}',
    ];
  }
}

/// The heading of automations, scenes and the Scenes page in search. A
/// place whose section is this lists under it.
const _automationsHeading = 'Automations';

/// How many words of [query] appear in [text]. Numbers and single letters
/// do not count, so "desk lamp 50" finds the desk lamp, then the desk plug.
int _hits(String query, String text) {
  final t = text.toLowerCase();
  return query
      .split(RegExp(r'\s+'))
      .where((w) => w.length > 1 && num.tryParse(w) == null && t.contains(w))
      .length;
}

/// The [items] with at least one hit, most hits first, keeping their order
/// otherwise.
List<T> _byHits<T>(List<T> items, int Function(T) hits) {
  final scored = [
    for (final (i, item) in items.indexed)
      if (hits(item) case final n when n > 0) (n, i, item),
  ]..sort((a, b) => a.$1 != b.$1 ? b.$1 - a.$1 : a.$2 - b.$2);
  return [for (final s in scored) s.$3];
}

/// The board parts whose name or job holds every word of [query], for
/// search: "motion" finds the motion sensor.
List<PinPart> partsMatching(String query) {
  final words = query.toLowerCase().split(RegExp(r'\s+'))
    ..removeWhere((w) => w.length < 2);
  if (words.isEmpty) return const [];
  return [
    for (final p in PinPart.values)
      if (p != PinPart.other &&
          words.every(
            (w) => '${p.label} ${p.detail} ${p.name}'.toLowerCase().contains(w),
          ))
        p,
  ];
}
