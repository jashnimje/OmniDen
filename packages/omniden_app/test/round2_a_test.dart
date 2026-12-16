import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_calls.dart';
import 'package:omniden_app/api/house_calls.dart';
import 'package:omniden_app/ui/add/add_by_hand_page.dart';
import 'package:omniden_app/ui/add/tuya_cloud_page.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/devices/device_controls.dart';
import 'package:omniden_app/ui/devices/device_page.dart';
import 'package:omniden_app/ui/devices/device_text.dart';
import 'package:omniden_app/ui/devices/light_panels.dart';
import 'package:omniden_app/ui/home/room_tile.dart';
import 'package:omniden_app/ui/home/run_section.dart';
import 'package:omniden_app/ui/home/tile_look.dart';

import 'fake_engine.dart';
import 'screen_harness.dart';
import 'tv_fixtures.dart';

/// The second verification round of Home, Devices, Add, the TV and the
/// lights: each fix with the check that fails without it.
void main() {
  Finder key(String k) => find.byKey(ValueKey(k));

  group('effect tiles', () {
    const names = [
      'Daylight',
      'Focus',
      'Relax',
      'TV time',
      'Night light',
      'Wake up',
      'Bedtime',
      'Plant growth',
      'Warm white',
      'Christmas',
    ];

    Future<void> pumpGrid(WidgetTester tester, {double scale = 1}) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(412, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SceneGrid(
                choices: [
                  for (final n in names)
                    {'value': n.toLowerCase(), 'label': n, 'group': 'static'},
                ],
                active: null,
                onPick: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// Whether any word of a tile's name starts on one line and ends on
    /// the next.
    bool breaksAWord(WidgetTester tester) {
      for (final n in names) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: key('scene-${n.toLowerCase()}'),
            matching: find.text(n),
          ),
        );
        var at = 0;
        for (final word in n.split(' ')) {
          final start = paragraph.getOffsetForCaret(
            TextPosition(offset: at),
            Rect.zero,
          );
          final end = paragraph.getOffsetForCaret(
            TextPosition(offset: at + word.length - 1),
            Rect.zero,
          );
          if (start.dy != end.dy) return true;
          at += word.length + 1;
        }
      }
      return false;
    }

    testWidgets('no name breaks mid-word on a phone', (tester) async {
      await pumpGrid(tester);
      expect(breaksAWord(tester), isFalse);
    });

    testWidgets('no name breaks mid-word at 200 % text', (tester) async {
      await pumpGrid(tester, scale: 2);
      expect(breaksAWord(tester), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tablet still fits more tiles a row than a phone', (
      tester,
    ) async {
      await pumpGrid(tester);
      final phone = SceneGridColumns.of(tester);
      tester.view.physicalSize = const Size(1280, 2400);
      await tester.pumpAndSettle();
      expect(SceneGridColumns.of(tester), greaterThan(phone));
    });
  });

  group('a light in colour', () {
    Json colourLamp() => {
      ...FakeEngine.lamp(
        state: {'state': true, 'dimming': 60, 'r': 255, 'g': 0, 'b': 0},
        extra: [
          {
            'id': 'white',
            'type': 'color_temp',
            'label': 'White',
            'stateKey': 'temp',
            'params': {
              'value': {
                'type': 'number',
                'min': 2200,
                'max': 6500,
                'unit': 'K',
              },
            },
          },
          {'id': 'colour', 'type': 'color_rgb', 'label': 'Colour'},
        ],
      ),
      'mode': {'kind': 'colour', 'label': 'Red'},
    };

    testWidgets('its warmth says why it has none, never a dash', (
      tester,
    ) async {
      final engine = FakeEngine()..devices = [colourLamp()];
      await pumpScreen(
        tester,
        engine,
        Scaffold(body: LightControls(device: DeviceView(colourLamp()))),
      );
      expect(find.text('Off while in colour'), findsOneWidget);
      expect(find.text('-'), findsNothing);
    });

    test('words for a light with no warmth reported', () {
      expect(noWarmthWords(DeviceView(colourLamp())), 'Off while in colour');
      expect(
        noWarmthWords(
          DeviceView({
            ...colourLamp(),
            'mode': {'kind': 'scene', 'label': 'Ocean'},
          }),
        ),
        'Off while in an effect',
      );
      expect(noWarmthWords(DeviceView(FakeEngine.lamp())), 'Not read yet');
    });
  });

  testWidgets('More settings shows the address as a labelled detail', (
    tester,
  ) async {
    final engine = FakeEngine()..devices = [FakeEngine.lamp()];
    await pumpScreen(tester, engine, const DevicePage(id: 'desk_lamp'));
    await openSectionKey(tester, 'device-more-desk_lamp');
    expect(
      find.descendant(
        of: key('device-details-desk_lamp'),
        matching: find.text('192.168.1.40'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: key('device-details-desk_lamp'),
        matching: find.text('Desk lamp'),
      ),
      findsOneWidget,
    );
    final address = key('device-address-desk_lamp');
    expect(
      find.descendant(of: address, matching: find.text('Address')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: address, matching: find.text('192.168.1.40')),
      findsOneWidget,
    );
  });

  test('the Name field gives an example for the kind, never one name for '
      'all', () {
    expect(nameExampleFor({'category': 'power'}), 'For example, Kettle plug');
    expect(
      nameExampleFor({'category': 'media', 'icon': 'tv'}),
      'For example, Living room TV',
    );
    expect(nameExampleFor({'category': 'lighting'}), 'For example, Desk lamp');
    expect(
      nameExampleFor({'category': 'presence', 'transport': 'virtual'}),
      'For example, Home',
    );
  });

  testWidgets('a page scrolled under its title fades out there, and not '
      'before it scrolls', (tester) async {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: TabPage(
          title: 'Home',
          children: (_) => [
            for (var i = 0; i < 40; i++)
              SizedBox(height: 72, child: Text('Tile $i')),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(key('page-top-fade'), findsNothing);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(key('page-top-fade'), findsOneWidget);
    // It never takes a tap from what is under it.
    expect(
      find.ancestor(
        of: key('page-top-fade'),
        matching: find.byType(IgnorePointer),
      ),
      findsWidgets,
    );
  });

  group('a room tile counts every kind', () {
    const room = RoomLights(
      id: 'living',
      name: 'Living room',
      lights: 2,
      lightsOn: 1,
      offline: 1,
      brightness: 16,
    );
    Json plug({bool on = false, bool online = true}) => {
      'id': 'tv_plug',
      'name': 'TV plug',
      'driver': 'mqtt_switch',
      'roomId': 'living',
      'online': online,
      'state': {'on': on},
      'capabilities': [
        {'id': 'power', 'type': 'toggle', 'label': 'Power', 'stateKey': 'on'},
      ],
    };
    const drivers = {
      'mqtt_switch': {'category': 'power'},
      'philips_wiz_udp': {'category': 'lighting'},
    };

    test('lights and a plug, each by kind', () {
      expect(
        roomTileSummary(room, [DeviceView(plug())], drivers),
        'Light on at 16% · plug off · 1 not answering',
      );
      expect(
        roomTileSummary(room, [DeviceView(plug(on: true))], drivers),
        'Light on at 16% · plug on · 1 not answering',
      );
    });

    test('a plug that is not answering counts with the lights that are '
        'not', () {
      expect(
        roomTileSummary(room, [DeviceView(plug(online: false))], drivers),
        'Light on at 16% · 2 not answering',
      );
    });

    test('a room of lights alone reads as before', () {
      expect(roomTileSummary(room, const [], drivers), room.summary);
    });
  });

  group('lights kept in their own units', () {
    Json hue({int bri = 127, int ct = 370}) => {
      'id': 'hue',
      'name': 'Hue lamp',
      'driver': 'philips_hue_light',
      'host': '192.168.1.9',
      'online': true,
      'state': {'on': true, 'bri': bri, 'ct': ct},
      'capabilities': [
        {'id': 'power', 'type': 'toggle', 'label': 'Power', 'stateKey': 'on'},
        {
          'id': 'brightness',
          'type': 'level',
          'label': 'Brightness',
          'stateKey': 'bri',
          'params': {
            'value': {'type': 'number', 'min': 1, 'max': 254},
          },
        },
        {
          'id': 'color_temp',
          'type': 'level',
          'label': 'White temperature in mireds (153 cool to 500 warm)',
          'stateKey': 'ct',
          'params': {
            'value': {
              'type': 'number',
              'min': 153,
              'max': 500,
              'unit': 'mired',
            },
          },
        },
      ],
    };
    Json tuya() => {
      ...hue(),
      'id': 'tuya',
      'driver': 'tuya_light',
      'state': {'on': true, 'bri': 1000, 'ct': 0},
      'capabilities': [
        {'id': 'power', 'type': 'toggle', 'label': 'Power', 'stateKey': 'on'},
        {
          'id': 'brightness',
          'type': 'level',
          'label': 'White brightness (10 dim to 1000 full)',
          'stateKey': 'bri',
          'params': {
            'value': {'type': 'number', 'min': 10, 'max': 1000},
          },
        },
        {
          'id': 'color_temp',
          'type': 'level',
          'label': 'White temperature (0 warm to 1000 cool)',
          'stateKey': 'ct',
          'params': {
            'value': {'type': 'number', 'min': 0, 'max': 1000},
          },
        },
      ],
    };

    test('a bridge light reads its brightness as a percent and its white '
        'in kelvin', () {
      final d = DeviceView(hue());
      expect(tileState(d), 'On · 50%');
      expect(stateLine(d), '50% · warm');
      expect(kelvinNow(d)!.round(), 2703);
    });

    test('a Tuya light reads 1000 as 100% and 0 as its warmest white', () {
      final d = DeviceView(tuya());
      expect(tileState(d), 'On · 100%');
      expect(kelvinNow(d), 2700);
    });

    testWidgets('its sliders say Brightness in percent and Warmth in '
        'kelvin', (tester) async {
      final engine = FakeEngine()..devices = [hue()];
      await pumpScreen(
        tester,
        engine,
        Scaffold(body: LightControls(device: DeviceView(hue()))),
      );
      expect(find.text('Brightness'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('Warmth'), findsOneWidget);
      expect(find.text('2703 K'), findsOneWidget);
      expect(find.textContaining('mired'), findsNothing);
      expect(find.text('127'), findsNothing);
    });
  });

  testWidgets('a key the TV cannot type plainly asks for the helper in '
      'plain words, with a button', (tester) async {
    final engine = tvEngine();
    engine.answers['remote.text'] = {
      'ok': false,
      'error': {
        'type': 'not_ready',
        'message':
            'the Omni Den helper on Lounge TV has no keyboard yet. Install '
            'it again from the TV\'s Mouse tab, or with omni tv $tvId '
            'helper install',
      },
    };
    await pumpTv(tester, engine);
    await openSectionKey(tester, 'tv-more-buttons');
    final box = key('tv-text');
    await tester.scrollUntilVisible(
      box,
      200,
      scrollable: find
          .descendant(of: key('tv-remote'), matching: find.byType(Scrollable))
          .first,
    );
    await tester.enterText(box, 'नमस्ते');
    await tester.ensureVisible(key('tv-text-send'));
    await tester.pumpAndSettle();
    await tester.tap(key('tv-text-send'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('The TV needs Omni Den\'s helper to type that.'),
      findsOneWidget,
    );
    expect(find.text('Install it'), findsOneWidget);
    expect(find.textContaining('tv.helper.install'), findsNothing);
    expect(find.textContaining(tvId), findsNothing);
  });

  testWidgets('the TV app row is read once while the TV shows its own '
      'home screen, not on every state read', (tester) async {
    final engine = tvEngine();
    engine.answers['tv.state'] = {
      ...engine.answers['tv.state']!,
      'app': 'com.android.tv.launcher',
    };
    await pumpTv(tester, engine);
    Future<void> inFront(String app, int volume) async {
      engine.eventsOut.add({
        'event': 'device.stateChanged',
        'device': tvDevice(
          state: {'power': 'on', 'app': app, 'volume': volume},
        ),
      });
      await tester.pumpAndSettle();
    }

    // The row is read again once the TV says what is in front. After that
    // it stays.
    await inFront('com.android.tv.launcher', 20);
    final before = engine.callsOf('tv.apps').length;
    expect(before, greaterThan(0));
    for (var v = 21; v < 26; v++) {
      await inFront('com.android.tv.launcher', v);
    }
    expect(engine.callsOf('tv.apps').length, before);
    // Another app in front that the row does not list asks again, once.
    await inFront('com.new.tv', 20);
    await inFront('com.new.tv', 21);
    expect(engine.callsOf('tv.apps').length, before + 1);
  });

  testWidgets('the Tuya key page names Wipro, a brand people add', (
    tester,
  ) async {
    await pumpScreen(tester, FakeEngine(), const TuyaCloudPage());
    expect(find.text('Tuya and Wipro keys'), findsWidgets);
    final manifest = File('../../drivers/tuya_plug.omni_driver.json')
        .readAsStringSync();
    expect(manifest, contains('Smart Life or Wipro app'));
  });

  testWidgets('a status chip is 32 dp to see and 48 dp to tap', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: OmniStatusChip(
              key: const ValueKey('chip'),
              label: 'Lights, 1 on',
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    final drawn = tester.getSize(
      find.descendant(
        of: key('chip'),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect(drawn.height, OmniFilterChip.statusHeight);
    expect(tester.getSize(key('chip')).height, greaterThanOrEqualTo(48));
  });

  test('a phone tile says its battery once', () {
    final phone = DeviceView({
      'id': 'this_phone',
      'name': 'This phone',
      'driver': 'phone',
      'online': true,
      'state': {'wifi_ssid': 'HomeWiFi', 'battery': 74},
      'capabilities': const <Object>[],
    });
    final line = OmniTile.lineOf(tileReading(phone), tileState(phone));
    expect(line, '74% · HomeWiFi');
    expect('%'.allMatches(line!).length, 1);
  });

  test('a scene tile says how many devices it sets', () {
    const scene = Scene(
      id: 'movie',
      name: 'Movie time',
      actions: [
        SceneAction('lamp.power'),
        SceneAction('lamp.brightness'),
        SceneAction('tv.power'),
      ],
    );
    expect(sceneDeviceCount(scene), 2);
    expect(sceneDevicesWords(2), '2 devices');
    expect(sceneDevicesWords(1), '1 device');
    final items = runItems([scene], const []);
    expect(items.single.devices, 2);
  });

  group('a streaming stick', () {
    testWidgets('has a remote, not a box to type key names into', (
      tester,
    ) async {
      final engine = FakeEngine()..devices = [streamingStick()];
      engine.answers['device.invoke'] = {'ok': true};
      await pumpScreen(tester, engine, const DevicePage(id: 'den_tv'));
      expect(key('text-den_tv.press_key'), findsNothing);
      expect(find.byType(OmniDPad), findsOneWidget);
      await tester.tap(key('remote-den_tv.press_key.Select'));
      await tester.pumpAndSettle();
      expect(engine.callsOf('device.invoke').last.$2, {
        'id': 'den_tv',
        'capability': 'press_key',
        'params': {'value': 'Select'},
      });
      // The everyday keys in front, the rest one tap down.
      for (final k in ['Back', 'Home', 'Play', 'VolumeDown', 'VolumeMute']) {
        expect(key('remote-den_tv.press_key.$k'), findsOneWidget);
      }
      expect(key('remote-den_tv.press_key.InputHDMI1'), findsNothing);
      await openSectionKey(tester, 'remote-more-den_tv.press_key');
      expect(find.text('Input HDMI 1'), findsWidgets);
    });

    testWidgets('shows no second Home button and no app id', (tester) async {
      final engine = FakeEngine()..devices = [streamingStick()];
      await pumpScreen(tester, engine, const DevicePage(id: 'den_tv'));
      for (final id in ['home', 'play_pause', 'volume_up', 'mute']) {
        expect(key('den_tv.$id'), findsNothing, reason: id);
      }
      expect(find.text('Id of the app on screen'), findsNothing);
      expect(find.text('App on screen'), findsOneWidget);
      // Opening an app by its number is one row, with the field a tap away.
      expect(key('text-den_tv.launch_app'), findsNothing);
      expect(find.text('Open an app by its Roku id'), findsOneWidget);
      await tester.tap(find.text('Open an app by its Roku id'));
      await tester.pumpAndSettle();
      expect(key('text-den_tv.launch_app'), findsOneWidget);
      expect(find.text('Roku id'), findsOneWidget);
    });
  });
}

/// How many tiles a row of the effect grid holds, read from the screen.
abstract final class SceneGridColumns {
  static int of(WidgetTester tester) {
    final tiles = find.descendant(
      of: find.byKey(const ValueKey('scene-tiles')),
      matching: find.byType(OmniTile),
    );
    final top = tester.getTopLeft(tiles.first).dy;
    return tiles
        .evaluate()
        .where((e) => tester.getTopLeft(find.byWidget(e.widget)).dy == top)
        .length;
  }
}

/// A streaming stick, as its driver manifest describes it.
Json streamingStick() => {
  'id': 'den_tv',
  'name': 'Den TV',
  'driver': 'roku_ecp',
  'host': '192.168.1.30',
  'online': true,
  'state': {'power_mode': true, 'app': 'Films', 'app_id': '12'},
  'capabilities': [
    {
      'id': 'power',
      'type': 'toggle',
      'label': 'Power (Roku TVs, a stick has no power off)',
      'stateKey': 'power_mode',
    },
    {
      'id': 'press_key',
      'type': 'text_command',
      'label': 'Press a remote key',
      'params': {
        'value': {
          'type': 'enum',
          'values': [
            'Home',
            'Back',
            'Select',
            'Up',
            'Down',
            'Left',
            'Right',
            'Play',
            'Rev',
            'Fwd',
            'VolumeUp',
            'VolumeDown',
            'VolumeMute',
            'ChannelUp',
            'InputHDMI1',
          ],
        },
      },
    },
    {'id': 'play_pause', 'type': 'action', 'label': 'Play or pause'},
    {'id': 'home', 'type': 'action', 'label': 'Home'},
    {'id': 'volume_up', 'type': 'action', 'label': 'Volume up'},
    {'id': 'volume_down', 'type': 'action', 'label': 'Volume down'},
    {'id': 'mute', 'type': 'action', 'label': 'Mute or unmute'},
    {
      'id': 'launch_app',
      'type': 'text_command',
      'label': 'Open an app by its Roku id (12 is Netflix, 837 is YouTube)',
      'params': {
        'value': {'type': 'string', 'pattern': '[A-Za-z0-9_.-]{1,64}'},
      },
    },
    {
      'id': 'app',
      'type': 'sensor',
      'label': 'App on screen',
      'stateKey': 'app',
    },
    {
      'id': 'app_id',
      'type': 'sensor',
      'label': 'Id of the app on screen',
      'stateKey': 'app_id',
    },
  ],
};
