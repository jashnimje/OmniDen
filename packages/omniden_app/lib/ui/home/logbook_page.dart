import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/engine_calls.dart' show Room;
import '../../api/history_calls.dart';
import '../../state/clock.dart' show hour12Provider;
import '../../state/providers.dart';
import '../design/design.dart';
import '../devices/device_text.dart' show clock;
import 'home_data.dart' show roomsProvider;

/// A logbook filter: its label and the kinds it shows.
typedef LogbookFilter = ({String label, List<String> kinds});

/// The filter chips, in order. The first shows everything.
const logbookFilters = <LogbookFilter>[
  (label: 'All', kinds: []),
  (label: 'Devices', kinds: ['device']),
  (label: 'Automations', kinds: ['automation']),
  (label: 'People', kinds: ['person']),
  (label: 'Modes and security', kinds: ['mode', 'security']),
];

/// "Today", "Yesterday", or the weekday and date, for a day's heading.
String logbookDay(DateTime at, {DateTime? now}) {
  // Calendar days, counted in UTC so a day with 23 or 25 hours (a clock
  // change) still counts as one.
  final day = DateTime.utc(at.year, at.month, at.day);
  final n = (now ?? DateTime.now()).toLocal();
  final days = DateTime.utc(n.year, n.month, n.day).difference(day).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${weekdays[at.weekday - 1]} ${at.day} ${months[at.month - 1]}';
}

/// The icon of a logbook entry's kind, here and on Home's Activity.
IconData logbookIcon(String kind) => switch (kind) {
  'device' => OmniIcons.device,
  'automation' => OmniIcons.automations,
  'person' => OmniIcons.person,
  'mode' => OmniIcons.home,
  'security' => OmniIcons.permissions,
  _ => OmniIcons.history,
};

/// The home logbook: one timeline, newest first, of devices changing,
/// automations running, people coming and going, and the house and
/// security modes changing, in plain words, with a filter per kind and
/// Earlier for the days before.
class LogbookPage extends ConsumerStatefulWidget {
  const LogbookPage({super.key, this.device});

  /// Only this device's entries, when given.
  final String? device;

  @override
  ConsumerState<LogbookPage> createState() => _LogbookPageState();
}

class _LogbookPageState extends ConsumerState<LogbookPage> {
  var _filter = 0;

  /// The one device, or the room (`room:<id>`), the entries are about.
  late String? _thing = widget.device;

  /// The one day shown, as YYYY-MM-DD, or null for every day.
  String? _day;
  List<LogbookEntry>? _entries;
  LogbookCursor? _next;
  String? _error;
  var _reading = false;

  /// Counts reads, so only the latest one's reply is shown: an older page
  /// that answers after the device, room, day or filter changed is dropped.
  var _generation = 0;

  /// How many entries one read asks for.
  static const page = 50;

  @override
  void initState() {
    super.initState();
    unawaited(_read(again: true));
  }

  Future<void> _read({required bool again}) async {
    if (_reading && !again) return;
    _reading = true;
    final generation = ++_generation;
    final r = await callEngine(
      ref,
      HistoryCalls.logbookList,
      HistoryCalls.logbookArgs(
        kinds: logbookFilters[_filter].kinds,
        device: _thing?.startsWith('room:') == true ? null : _thing,
        room: _thing?.startsWith('room:') == true
            ? _thing!.substring('room:'.length)
            : null,
        day: _day,
        next: again ? null : _next,
        limit: page,
      ),
    );
    if (generation != _generation) return;
    _reading = false;
    if (!mounted) return;
    if (r['ok'] != true) {
      setState(() => _error = 'The logbook did not load.');
      return;
    }
    final got = LogbookRead.of(r);
    setState(() {
      _error = null;
      _entries = [if (!again) ...?_entries, ...got.entries];
      _next = got.next;
    });
  }

  void _pick(int i) {
    if (i == _filter) return;
    setState(() {
      _filter = i;
      _entries = null;
      _next = null;
    });
    unawaited(_read(again: true));
  }

  void _again() {
    setState(() {
      _entries = null;
      _next = null;
    });
    unawaited(_read(again: true));
  }

  /// One device or one room, or everything: picks with a row tap.
  Future<void> _pickThing() async {
    final devices = [
      for (final d in ref.read(devicesProvider).value ?? const <Json>[])
        if (d['id'] is String) d,
    ]..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
    final rooms = ref.read(roomsProvider).value ?? const <Room>[];
    final picked = await showPickerSheet<String>(
      context,
      title: 'Show what happened to',
      selected: _thing ?? '',
      sections: [
        const PickerSection([
          PickerItem(
            key: ValueKey('logbook-thing-all'),
            value: '',
            title: 'Everything',
          ),
        ]),
        if (rooms.isNotEmpty)
          PickerSection(title: 'Rooms', [
            for (final r in rooms)
              PickerItem(
                key: ValueKey('logbook-room-${r.id}'),
                value: 'room:${r.id}',
                title: r.name,
                icon: OmniIcons.room,
              ),
          ]),
        PickerSection(title: 'Devices', [
          for (final d in devices)
            PickerItem(
              key: ValueKey('logbook-device-${d['id']}'),
              value: '${d['id']}',
              title: '${d['name']}',
              subtitle: d['room'] as String?,
            ),
        ]),
      ],
    );
    if (picked == null || picked == (_thing ?? '')) return;
    _thing = picked.isEmpty ? null : picked;
    _again();
  }

  static String _key(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Any day, or one of the last two weeks: picks with a row tap.
  Future<void> _pickDay() async {
    final now = DateTime.now();
    final picked = await showPickerSheet<String>(
      context,
      title: 'Show one day',
      selected: _day ?? '',
      sections: [
        PickerSection([
          const PickerItem(
            key: ValueKey('logbook-day-any'),
            value: '',
            title: 'Every day',
          ),
          for (var i = 0; i < 14; i++)
            PickerItem(
              key: ValueKey('logbook-day-$i'),
              value: _key(DateTime(now.year, now.month, now.day - i)),
              title: logbookDay(DateTime(now.year, now.month, now.day - i)),
            ),
        ]),
      ],
    );
    if (picked == null || picked == (_day ?? '')) return;
    _day = picked.isEmpty ? null : picked;
    _again();
  }

  String get _thingLabel {
    final thing = _thing;
    if (thing == null) return 'Everything';
    if (thing.startsWith('room:')) {
      final id = thing.substring('room:'.length);
      return (ref.read(roomsProvider).value ?? const <Room>[])
              .where((r) => r.id == id)
              .firstOrNull
              ?.name ??
          id;
    }
    return '${(ref.read(devicesProvider).value ?? const <Json>[]).where((d) => d['id'] == thing).firstOrNull?['name'] ?? thing}';
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    final hour12 = ref.watch(hour12Provider);
    // Read so the device and room filter can offer every room.
    ref.watch(roomsProvider);
    final palette = OmniPalette.of(context);
    return ListPage(
      key: const ValueKey('logbook-page'),
      title: 'Logbook',
      filters: OmniChipRow(
        children: [
          // One device or room, and one day, beside the kinds.
          OmniFilterChip(
            key: const ValueKey('logbook-thing'),
            label: _thingLabel,
            icon: OmniIcons.devices,
            selected: _thing != null,
            onTap: _pickThing,
          ),
          OmniFilterChip(
            key: const ValueKey('logbook-day'),
            label: _day == null
                ? 'Every day'
                : logbookDay(DateTime.parse(_day!)),
            icon: OmniIcons.time,
            selected: _day != null,
            onTap: _pickDay,
          ),
          for (final (i, f) in logbookFilters.indexed)
            OmniFilterChip(
              key: ValueKey('logbook-filter-$i'),
              label: f.label,
              selected: i == _filter,
              onTap: () => _pick(i),
            ),
        ],
      ),
      state: _error != null && entries == null
          ? OmniLoad.error(_error!, () => _read(again: true))
          : entries == null
          ? const OmniLoad.loading()
          : entries.isEmpty
          ? const OmniLoad.empty()
          : OmniLoad.data(error: _error, onRetry: () => _read(again: false)),
      empty: OmniEmptyState(
        key: const ValueKey('logbook-empty'),
        icon: OmniIcons.history,
        title: _filter == 0 && _thing == null && _day == null
            ? 'Nothing has happened yet'
            : 'Nothing here yet',
        message: 'What changes, runs and who comes and goes shows here.',
        compact: _filter != 0 || _thing != null || _day != null,
      ),
      children: (context) {
        // One section a day, its entries one plain collection.
        final days = <(String, List<Widget>)>[];
        final list = entries ?? const <LogbookEntry>[];
        for (final (i, e) in list.indexed) {
          final heading = logbookDay(e.at);
          if (days.isEmpty || days.last.$1 != heading) {
            days.add((heading, []));
          }
          days.last.$2.add(
            OmniListRow(
              key: ValueKey('logbook-$i'),
              icon: logbookIcon(e.kind),
              title: e.title,
              subtitle: e.text,
              value: clock(e.at, hour12: hour12),
              valueColor: e.failed ? palette.bad : palette.muted,
              dot: e.failed ? StatusKind.problem : null,
              semanticLabel:
                  '${e.title}, ${e.text}, ${clock(e.at, hour12: hour12)}',
            ),
          );
        }
        final rows = <Widget>[
          for (final (heading, entries) in days)
            OmniSection(
              title: heading,
              children: [OmniListGroup.collection(children: entries)],
            ),
        ];
        if (_next != null) {
          rows.add(
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const ValueKey('logbook-earlier'),
                onPressed: () => _read(again: false),
                child: const Text('Earlier'),
              ),
            ),
          );
        }
        return rows;
      },
    );
  }
}
