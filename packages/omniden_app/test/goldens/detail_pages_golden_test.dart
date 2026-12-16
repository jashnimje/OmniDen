import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/hub_mode.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/tools/samples/sample_index.dart';
import 'package:omniden_app/ui/automations/test_run.dart';
import 'package:omniden_app/ui/boards/board_page.dart';
import 'package:omniden_app/ui/devices/open_device.dart';
import 'package:omniden_app/ui/home/quick_sheet.dart';
import 'package:omniden_app/ui/ir/ir_remote_page.dart';
import 'package:omniden_app/ui/learn/learn_data.dart';
import 'package:omniden_app/ui/learn/lesson_page.dart';
import 'package:omniden_app/ui/settings/home_location_page.dart';
import 'package:omniden_app/ui/settings/hub_page.dart';
import 'package:omniden_app/ui/settings/places_page.dart';
import 'package:omniden_app/ui/simulator/sim_host.dart';
import 'package:omniden_app/ui/tags/tag_page.dart';
import 'package:omniden_app/ui/tools/samples_page.dart';
import 'package:omniden_app/ui/tools/tool_providers.dart';
import 'package:omniden_engine/omniden_engine.dart'
    show InMemorySecretStore, OmniEngine;

import '../boards_test.dart' show board, describe;
import '../devices_b5/wled_page_test.dart' show wledEngine;
import '../fake_engine.dart';
import '../home_devices_test.dart' show household;
import '../ir/ir_fixtures.dart';
import '../phone_device_test.dart' show phoneEngine, phoneId;
import '../tags_test.dart' show WritingNfc, tag;
import '../tv_fixtures.dart';
import 'golden_harness.dart';

/// Every detail page of docs/design/ui-system-design.md batch 2, in both
/// themes and at the two wider windows: each kind of device, the remotes,
/// the board, tag, sensor, weather, speaker and LED strip, places and the
/// hub, a lesson, a sample and a test run, plus the not-answering problem
/// on a light, a board and the Home tile sheet.

/// A plug: power and nothing else.
Map<String, Object?> _plug() => {
  'id': 'kettle',
  'name': 'Kettle',
  'driver': 'shelly_plus_switch',
  'host': '192.168.1.9',
  'room': 'Kitchen',
  'roomId': 'kitchen',
  'settings': const <String, Object?>{},
  'state': {'output': true},
  'capabilities': [
    {'id': 'power', 'type': 'toggle', 'label': 'Power', 'stateKey': 'output'},
  ],
};

/// This phone: two switches Android does not report, actions, an event
/// and its battery.
Map<String, Object?> _thisPhone() => {
  'id': 'this_phone',
  'name': 'This phone',
  'driver': 'phone',
  'room': 'Study',
  'roomId': 'study',
  'state': {'screen_on': true, 'battery': 74, 'charging': false},
  'capabilities': [
    {'id': 'torch', 'type': 'toggle', 'label': 'Torch'},
    {'id': 'dnd', 'type': 'toggle', 'label': 'Do Not Disturb'},
    {'id': 'vibrate', 'type': 'action', 'label': 'Vibrate', 'params': {}},
    {'id': 'ring', 'type': 'action', 'label': 'Ring', 'params': {}},
    {'id': 'call', 'type': 'event', 'label': 'A call comes in'},
    {
      'id': 'battery',
      'type': 'sensor',
      'label': 'Battery',
      'stateKey': 'battery',
    },
  ],
};

Map<String, Object?> _weather() => {
  'id': 'weather_at_home',
  'name': 'Weather at home',
  'driver': 'weather',
  'host': '',
  'settings': const <String, Object?>{},
  'state': {'temperature': 24.4, 'condition': 'Partly cloudy'},
  'capabilities': const <Object?>[],
};

FakeEngine _speaker() => FakeEngine()
  ..devices = [
    {
      'id': 'kitchen',
      'name': 'Kitchen speaker',
      'driver': 'sonos_upnp',
      'room': 'Kitchen',
      'state': const <String, Object?>{},
      'capabilities': const <Object?>[],
    },
  ]
  ..answers['media.state'] = {
    'ok': true,
    'id': 'kitchen',
    'backend': 'sonos',
    'features': ['nowPlaying', 'control', 'seek', 'volume', 'playUrl'],
    'nowPlaying': {
      'state': 'playing',
      'title': 'Morning song',
      'artist': 'A band',
      'album': 'An album',
      'positionMs': 65000,
      'durationMs': 200000,
      'volume': 35,
      'muted': false,
    },
  }
  ..answers['sonos.groups'] = {
    'ok': true,
    'id': 'kitchen',
    'group': 'K:7',
    'groups': [
      {
        'id': 'K:7',
        'coordinator': 'K',
        'name': 'Kitchen',
        'members': [
          {
            'uuid': 'K',
            'name': 'Kitchen',
            'thing': 'kitchen',
            'coordinator': true,
          },
          {
            'uuid': 'D',
            'name': 'Dining',
            'thing': 'dining',
            'coordinator': false,
          },
        ],
      },
    ],
  }
  ..answerers['media.browse'] = (_) => {
    'ok': true,
    'id': 'kitchen',
    'items': const <Object?>[],
  };

FakeEngine _places() => FakeEngine()
  ..answers['zone.list'] = {
    'ok': true,
    'zones': [
      {
        'id': 'home',
        'name': 'Home',
        'place': 'home',
        'inside': false,
        'wifi': {
          'ssids': ['HomeNet'],
          'bssids': <String>[],
          'required': false,
        },
      },
    ],
    'needGeo': const <String>[],
  }
  ..answers['device.list'] = {
    'ok': true,
    'devices': [
      {
        'id': 'jade',
        'name': 'Jade',
        'driver': 'person',
        'state': {'home': true, 'place': 'home', 'homeSource': 'wifi'},
        'capabilities': const <Object?>[],
      },
      {
        'id': 'phone',
        'name': 'Phone',
        'driver': 'phone',
        'settings': {'person': 'jade'},
        'state': const <String, Object?>{},
        'capabilities': const <Object?>[],
      },
    ],
  }
  ..answers['home.location'] = {'ok': true, 'location': null};

Map<String, Object?> _run(String id, {required bool ok, bool dryRun = false}) {
  // Yesterday evening by the wall clock, which the test run page reads, so
  // the runs say "Yesterday 18:30" whenever the test runs.
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day - 1, 18, 30);
  return {
    'run': id,
    'flow': 'arrive_home',
    'dryRun': dryRun,
    'outcome': ok ? 'completed' : 'failed',
    'startedAt': start.toIso8601String(),
    'finishedAt': start
        .add(const Duration(milliseconds: 1400))
        .toIso8601String(),
    'nodes': [
      {'node': 'when', 'type': 'on', 'port': 'out'},
      {'node': 'tv', 'type': 'device_capability', 'port': 'out'},
      {
        'node': 'bulb',
        'type': 'device_capability',
        'port': ok ? 'out' : 'error',
        if (!ok) 'error': 'Hall bulb timed out',
      },
    ],
  };
}

FakeEngine _testRun() => household()
  ..answers['automation.dry_run'] = {
    'ok': true,
    'run': _run('dry', ok: true, dryRun: true),
  }
  ..answers['automation.get'] = {
    'ok': true,
    'name': 'Arrive home',
    'flow': {
      'nodes': [
        {'id': 'when', 'label': 'When I get home'},
        {'id': 'tv', 'label': 'TV · power on'},
        {'id': 'bulb', 'label': 'Hall bulb · on, 70%'},
      ],
    },
  }
  ..answers['automation.log'] = {
    'ok': true,
    'runs': [_run('r2', ok: true), _run('r1', ok: false)],
  };

FakeEngine _withDevices(List<Map<String, Object?>> devices) =>
    household()..devices = devices;

/// The board answering, or never answering ([failed]).
FakeEngine _board({bool failed = false}) => FakeEngine()
  ..devices = [board]
  ..answers['board.describe'] = failed
      ? {
          'ok': false,
          'error': {'type': 'timeout', 'message': 'no answer'},
        }
      : {
          'ok': true,
          'id': 'desk',
          'live': true,
          'describe': describe,
          'bootPins': [2, 5],
          'warnings': const <Object?>[],
        };

/// The replies of one lesson, read from a real engine once.
final _lesson = <String, Map<String, Object?>>{};

Future<void> _readLesson() async {
  final home = await Directory.systemTemp.createTemp('omni_golden_learn');
  final engine = await OmniEngine.open(
    home: home,
    secrets: InMemorySecretStore(),
  );
  _lesson['list'] = await engine.handle('learn.list', const {});
  _lesson['show'] = await engine.handle('learn.show', {
    'id': 'uno-06',
    'program': true,
  });
  _lesson['wiring'] = await engine.handle('learn.wiring', {'id': 'uno-06'});
}

FakeEngine _lessonEngine() => FakeEngine()
  ..answers['learn.list'] = _lesson['list']!
  ..answers['learn.show'] = _lesson['show']!
  ..answers['learn.wiring'] = _lesson['wiring']!
  ..answers['board.ports'] = {'ok': true, 'ports': <String>[]};

/// Opens the Home tile sheet of [id] over a plain page.
class _QuickSheetOpener extends StatefulWidget {
  const _QuickSheetOpener({required this.id});

  final String id;

  @override
  State<_QuickSheetOpener> createState() => _QuickSheetOpenerState();
}

class _QuickSheetOpenerState extends State<_QuickSheetOpener> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => showQuickSheet(context, widget.id),
    );
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox.expand());
}

typedef _Case = Future<void> Function(
  WidgetTester tester,
  Size size,
  Brightness b,
);

/// [page] pushed with the test engine [engine] and [overrides].
_Case _page(
  FakeEngine Function() engine,
  Widget page, {
  List<Override> overrides = const [],
  bool pushed = true,
}) =>
    (tester, size, b) => pumpGoldenScreen(
      tester,
      engine(),
      page,
      size: size,
      brightness: b,
      overrides: overrides,
      pushed: pushed,
    );

final _tv = [
  phoneFilesProvider.overrideWithValue(FakePhoneFiles()),
  tvPollProvider.overrideWithValue(const Duration(hours: 1)),
];

final _cases = <String, (_Case, {bool wide})>{
  // A light that does not answer: the one problem shape.
  'detail-offline': (
    _page(household, const DeviceRoute(id: 'hall_bulb')),
    wide: true,
  ),
  'detail-plug': (
    _page(() => _withDevices([_plug()]), const DeviceRoute(id: 'kettle')),
    wide: true,
  ),
  'detail-phone': (
    _page(
      () => _withDevices([_thisPhone()]),
      const DeviceRoute(id: 'this_phone'),
    ),
    wide: true,
  ),
  'detail-sensor': (
    _page(household, const DeviceRoute(id: 'room_temp')),
    wide: true,
  ),
  'detail-weather': (
    _page(
      () => _withDevices([_weather()]),
      const DeviceRoute(id: 'weather_at_home'),
    ),
    wide: true,
  ),
  'detail-speaker': (
    _page(_speaker, const DeviceRoute(id: 'kitchen')),
    wide: true,
  ),
  'detail-strip': (
    _page(wledEngine, const DeviceRoute(id: 'strip')),
    wide: true,
  ),
  'detail-ir-tv': (
    _page(irEngine, const IrRemotePage(id: 'living_tv')),
    wide: true,
  ),
  'detail-ir-ac': (
    _page(irEngine, const IrRemotePage(id: 'bedroom_ac')),
    wide: true,
  ),
  // Another phone's keys, under More, Remote.
  'detail-phone-remote': (
    (tester, size, b) async {
      await pumpGoldenScreen(
        tester,
        phoneEngine(),
        const DeviceRoute(id: phoneId),
        size: size,
        brightness: b,
        overrides: _tv,
      );
      await tester.tap(find.byKey(const ValueKey('tv-tab-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tv-more-remote')));
      await tester.pumpAndSettle();
    },
    wide: true,
  ),
  'detail-tv-apps': (
    (tester, size, b) async {
      await pumpGoldenScreen(
        tester,
        tvEngine(),
        const DeviceRoute(id: tvId),
        size: size,
        brightness: b,
        overrides: _tv,
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('tv-tabs')),
          matching: find.text('Apps'),
        ),
      );
      await tester.pumpAndSettle();
    },
    wide: true,
  ),
  'detail-board': (_page(_board, const BoardPage(id: 'desk')), wide: true),
  'detail-board-offline': (
    _page(() => _board(failed: true), const BoardPage(id: 'desk')),
    wide: true,
  ),
  'detail-tag': (
    _page(
      // Two minutes back at any hour, so the hero always reads
      // "Scanned 2 min ago" and the image does not move with the clock.
      () => FakeEngine()
        ..devices = [
          tag(
            state: {
              'last_scanned': DateTime.now()
                  .toUtc()
                  .subtract(const Duration(minutes: 2))
                  .toIso8601String(),
              'last_source': 'phone',
            },
          ),
        ],
      const TagPage(id: 'front_door'),
      overrides: [nfcAdapterProvider.overrideWithValue(WritingNfc())],
    ),
    wide: true,
  ),
  'detail-places': (_page(_places, const PlacesPage()), wide: true),
  'detail-home-location': (
    _page(
      () =>
          FakeEngine()
            ..answers['home.location'] = {'ok': true, 'location': null},
      const HomeLocationPage(),
    ),
    wide: true,
  ),
  'detail-hub': (
    _page(
      FakeEngine.new,
      const HubPage(),
      overrides: [homeModeProvider.overrideWith((ref) async => HomeMode.phone)],
    ),
    wide: true,
  ),
  'detail-lesson': (
    _page(
      _lessonEngine,
      const LessonPage(id: 'uno-06'),
      overrides: [
        learnSimHostProvider.overrideWithValue(LocalSimHost.new),
        flashRouteProvider.overrideWithValue(FlashRoute.phone),
      ],
    ),
    wide: true,
  ),
  'detail-sample': (
    (tester, size, b) => pumpGoldenScreen(
      tester,
      FakeEngine(),
      SamplePage(
        sample: parseSampleIndex(
          File('assets/samples/index.json').readAsStringSync(),
        ).first,
      ),
      size: size,
      brightness: b,
      overrides: [flashRouteProvider.overrideWithValue(FlashRoute.phone)],
    ),
    wide: true,
  ),
  'detail-test-run': (
    _page(_testRun, const TestRunPage(name: 'Arrive home', id: 'arrive_home')),
    wide: true,
  ),
  // The Home tile sheet of a light that does not answer.
  'sheet-quick-offline': (
    _page(household, const _QuickSheetOpener(id: 'hall_bulb'), pushed: false),
    wide: false,
  ),
};

void main() {
  setUpGoldens();
  setUpAll(_readLesson);

  for (final MapEntry(key: name, value: (run, wide: wide)) in _cases.entries) {
    for (final b in Brightness.values) {
      testWidgets('$name, ${b.name}', (tester) async {
        await run(tester, phone, b);
        await expectGolden('${b.name}/$name');
      });
    }
    if (wide) {
      for (final (label, size) in [('900', medium), ('1280', large)]) {
        testWidgets('$name, dark, $label dp', (tester) async {
          await run(tester, size, Brightness.dark);
          await expectGolden('wide/$name-$label');
        });
      }
    }
  }
}
