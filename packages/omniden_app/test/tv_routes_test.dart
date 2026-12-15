import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/devices/open_device.dart';
import 'package:omniden_app/ui/tv/tv_controller.dart';
import 'package:omniden_app/ui/tv/tv_page.dart';
import 'package:omniden_app/ui/tv/tv_remote.dart';
import 'package:omniden_engine/omniden_engine.dart' show tvKeyCodes;

import 'fake_engine.dart';
import 'screen_harness.dart';
import 'tv_fixtures.dart';

/// A TV added by the code it shows: the remote protocol is its only route.
Map<String, Object?> remoteTv({
  bool paired = true,
  bool lost = false,
  Map<String, Object?>? state,
}) => {
  ...tvDevice(state: state),
  'driver': 'android_tv_remote',
  'remote': {'paired': paired, if (lost) 'lost': true},
  'pairing': {
    'method': 'code',
    'prompt':
        'Keep the TV on. Start pairing, then type the code the TV shows '
        'into Omni Den',
  },
};

/// An Android TV over ADB, with its remote paired as a second route when
/// [remotePaired].
Map<String, Object?> adbTv({bool remotePaired = false}) => {
  ...tvDevice(),
  'remote': {'paired': remotePaired},
  'pairing': {
    'method': 'adb',
    'prompt': 'When the TV asks "Allow USB debugging?", choose Allow',
  },
};

FakeEngine remoteEngine({Map<String, Object?>? device}) {
  final engine = tvEngine()..devices = [device ?? remoteTv()];
  engine.answers.addAll({
    'remote.state': {
      'ok': true,
      'id': tvId,
      'kind': 'androidTv',
      'power': 'on',
      'app': 'com.google.android.youtube.tv',
      'volume': 40,
      'muted': false,
    },
    'remote.apps': {
      'ok': true,
      'apps': [
        {'id': 'com.netflix.ninja', 'name': 'com.netflix.ninja'},
        {'id': 'com.google.android.youtube.tv', 'name': 'YouTube'},
      ],
    },
  });
  return engine;
}

/// The page a device row opens, as the Devices tab opens it.
Future<void> pumpRoute(WidgetTester tester, FakeEngine engine) => pumpScreen(
  tester,
  engine,
  const DeviceRoute(id: tvId),
  overrides: [tvPollProvider.overrideWithValue(const Duration(hours: 1))],
);

void main() {
  Finder remoteScroll() => find
      .descendant(
        of: find.byKey(const ValueKey('tv-remote')),
        matching: find.byType(Scrollable),
      )
      .first;

  Future<void> tapKey(WidgetTester tester, String key, {bool long = false}) =>
      tapFound(tester, find.byKey(ValueKey(key)), long: long);

  group('a TV with only its remote', () {
    late FakeEngine engine;

    setUp(() => engine = remoteEngine());

    testWidgets('opens the TV page and reads the remote, never ADB', (
      tester,
    ) async {
      await pumpRoute(tester, engine);
      expect(find.byType(TvPage), findsOneWidget);
      expect(argsOf(engine, 'remote.state').first, {'id': tvId});
      expect(engine.callsOf('tv.state'), isEmpty);
      expect(engine.callsOf('tv.keys'), isEmpty);
      expect(engine.callsOf('tv.apps'), isEmpty);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('tv-app'))).data,
        'YouTube',
      );
      expect(find.textContaining('vol'), findsNothing);
      // Apps and Screen need ADB, so there is no switch of one tab.
      expect(find.byKey(const ValueKey('tv-tabs')), findsNothing);
      expect(find.byKey(const ValueKey('key-23')), findsOneWidget);
    });

    testWidgets('every key goes to remote.key by the name the engine takes', (
      tester,
    ) async {
      await pumpRoute(tester, engine);
      // In front, then under More buttons. Power is the header's only.
      const pressed = [23, 19, 4, 3, 82, 85, 25, 164, 24];
      const more = [89, 90, 167, 178, 166, 219];
      for (final code in pressed) {
        await tapKey(tester, 'key-$code');
      }
      await tapKey(tester, 'key-3', long: true);
      await openSectionKey(tester, 'tv-more-buttons');
      for (final code in more) {
        await tapKey(tester, 'key-$code');
      }
      expect(argsOf(engine, 'remote.key'), [
        for (final name in [
          'ok',
          'up',
          'back',
          'home',
          'menu',
          'play_pause',
          'volume_down',
          'mute',
          'volume_up',
        ])
          {'id': tvId, 'key': name},
        {'id': tvId, 'key': 'home', 'longPress': true},
        for (final name in [
          'rewind',
          'fast_forward',
          'channel_down',
          'tv_input',
          'channel_up',
          'assistant',
        ])
          {'id': tvId, 'key': name},
      ]);
      expect(engine.callsOf('tv.key'), isEmpty);
    });

    testWidgets('the header mutes over the remote and power uses '
        'remote.power', (tester) async {
      await pumpRoute(tester, engine);
      await tapKey(tester, 'tv-mute');
      await tapKey(tester, 'tv-header-power');
      expect(argsOf(engine, 'remote.key'), [
        {'id': tvId, 'key': 'mute'},
      ]);
      expect(argsOf(engine, 'remote.power'), [
        {'id': tvId, 'on': false},
      ]);
      // The remote steps the volume: the level only shows.
      await tester.tap(find.byKey(const ValueKey('tv-volume')));
      await tester.pumpAndSettle();
      expect(engine.callsOf('tv.volume'), isEmpty);
    });

    testWidgets('the number pad sends digits by name', (tester) async {
      await pumpRoute(tester, engine);
      await openSectionKey(tester, 'tv-more-buttons');
      await tapKey(tester, 'key-12');
      await tapKey(tester, 'key-7');
      expect(
        [for (final a in argsOf(engine, 'remote.key')) a['key']],
        ['5', '0'],
      );
    });

    testWidgets('the box types any language with remote.text', (tester) async {
      await pumpRoute(tester, engine);
      final box = find.byKey(const ValueKey('tv-text'));
      await tester.ensureVisible(box);
      await tester.enterText(box, 'नमस्ते stranger things');
      await tapKey(tester, 'tv-text-send');
      expect(argsOf(engine, 'remote.text').single, {
        'id': tvId,
        'text': 'नमस्ते stranger things',
      });
      expect(engine.callsOf('tv.text'), isEmpty);
      expect(tester.widget<TextField>(box).controller!.text, isEmpty);
    });

    testWidgets('the app row lists remote.apps and opens one with '
        'remote.launch', (tester) async {
      await pumpRoute(tester, engine);
      expect(argsOf(engine, 'remote.apps').single, {'id': tvId});
      await tapKey(tester, 'tv-launch-com.netflix.ninja');
      expect(argsOf(engine, 'remote.launch').single, {
        'id': tvId,
        'app': 'com.netflix.ninja',
      });
      expect(find.text('Netflix'), findsWidgets);
      expect(engine.callsOf('tv.app'), isEmpty);
    });

    testWidgets('the touchpad turns swipes into arrows and a tap into OK', (
      tester,
    ) async {
      await pumpRoute(tester, engine);
      await tapKey(tester, 'tv-pad-touch');
      final pad = find.byKey(const ValueKey('tv-touchpad'));
      expect(pad, findsOneWidget);
      expect(find.byKey(const ValueKey('key-19')), findsNothing);
      await tester.timedDrag(
        pad,
        const Offset(0, -100),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      await tester.timedDrag(
        pad,
        const Offset(50, 0),
        const Duration(milliseconds: 200),
      );
      await tester.pumpAndSettle();
      await tester.tap(pad);
      await tester.pumpAndSettle();
      final keys = [for (final a in argsOf(engine, 'remote.key')) a['key']];
      expect(keys.where((k) => k == 'up').length, inInclusiveRange(1, 2));
      expect(keys.sublist(keys.length - 2), ['right', 'ok']);
      expect(keys.toSet(), {'up', 'right', 'ok'});
    });

    testWidgets('the tools that need ADB show once as one card that runs the '
        'ADB pairing', (tester) async {
      await pumpRoute(tester, engine);
      final card = find.byKey(const ValueKey('tv-adb-card'));
      await tester.scrollUntilVisible(card, 300, scrollable: remoteScroll());
      expect(card, findsOneWidget);
      expect(
        find.text(
          'Turn on network debugging on the TV to also get files, '
          'mirroring and the console.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('tv-tools')), findsNothing);
      expect(find.byKey(const ValueKey('tv-remote-pair-card')), findsNothing);
      engine.answers['remote.adb'] = {
        'ok': true,
        'id': tvId,
        'driver': 'android_tv_adb',
        'paired': true,
        'message': 'Lounge TV takes ADB now',
      };
      await tapKey(tester, 'tv-adb-pair');
      expect(find.textContaining('turn on network debugging'), findsOneWidget);
      expect(engine.callsOf('remote.adb'), isEmpty);
      await tapKey(tester, 'pair-start');
      expect(argsOf(engine, 'remote.adb').single, {'id': tvId});
      expect(find.text('Lounge TV takes ADB now'), findsOneWidget);
      expect(engine.callsOf('device.list').length, greaterThan(1));
    });

    testWidgets('a mouse needs ADB, so the keys offer only the gamepad', (
      tester,
    ) async {
      await pumpRoute(tester, engine);
      await openRemoteMode(tester);
      expect(find.byKey(const ValueKey('tv-remote-mode-gamepad')), findsOne);
      expect(find.byKey(const ValueKey('tv-remote-mode-mouse')), findsNothing);
    });

    testWidgets('a TV that gains ADB gets its tabs and tools at once', (
      tester,
    ) async {
      await pumpRoute(tester, engine);
      expect(find.byKey(const ValueKey('tv-tabs')), findsNothing);
      engine.devices = [adbTv(remotePaired: true)];
      engine.eventsOut.add({'event': 'device.changed', 'id': tvId});
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tv-tabs')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-adb-card')), findsNothing);
      expect(engine.callsOf('tv.keys'), isNotEmpty);
    });
  });

  group('a TV with only its remote that is not paired', () {
    testWidgets('shows Pair as the one thing to do, not Not answering', (
      tester,
    ) async {
      final engine = remoteEngine(device: remoteTv(paired: false));
      engine.answers['remote.state'] = {
        'ok': false,
        'error': {
          'type': 'needs_user',
          'message': 'Lounge TV is not paired with Omni Den yet',
        },
      };
      await pumpRoute(tester, engine);
      expect(find.byKey(const ValueKey('tv-pair')), findsOneWidget);
      expect(find.text('Pair Lounge TV'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('tv-power-state'))).data,
        'Not paired yet',
      );
      expect(find.byKey(const ValueKey('tv-offline')), findsNothing);
      expect(find.textContaining('Not answering'), findsNothing);
      expect(find.byKey(const ValueKey('key-23')), findsNothing);
      engine.answerers['device.pair'] = (args) => args['code'] == null
          ? {'ok': true, 'paired': false, 'needsCode': true}
          : {'ok': true, 'paired': true, 'message': 'Lounge TV is paired'};
      await tapKey(tester, 'tv-pair');
      await tapKey(tester, 'pair-start');
      expect(argsOf(engine, 'device.pair').single, {'id': tvId});
      expect(find.byKey(const ValueKey('pair-code')), findsOneWidget);
      engine.devices = [remoteTv()];
      engine.answers.remove('remote.state');
      engine.answers['remote.state'] = {'ok': true, 'power': 'on'};
      await tester.enterText(find.byKey(const ValueKey('pair-code')), 'a1b2c3');
      await tapKey(tester, 'pair-send-code');
      expect(argsOf(engine, 'device.pair').last, {
        'id': tvId,
        'code': 'A1B2C3',
      });
      await tapKey(tester, 'pair-done');
      // Paired: the remote is back.
      expect(find.byKey(const ValueKey('tv-pair')), findsNothing);
      expect(find.byKey(const ValueKey('key-23')), findsOneWidget);
    });

    testWidgets('a TV that no longer trusts this phone says to pair again', (
      tester,
    ) async {
      final engine = remoteEngine(device: remoteTv(paired: false, lost: true));
      engine.answers['remote.state'] = {
        'ok': false,
        'error': {
          'type': 'needs_user',
          'message': 'Lounge TV no longer trusts Omni Den',
        },
      };
      await pumpRoute(tester, engine);
      expect(find.text('Pair Lounge TV again'), findsOneWidget);
      expect(find.text('Pair again'), findsOneWidget);
    });

    testWidgets('a read that finds the pairing lost switches to Pair', (
      tester,
    ) async {
      final engine = remoteEngine();
      engine.answers['remote.state'] = {
        'ok': false,
        'error': {
          'type': 'needs_user',
          'message': 'Lounge TV no longer trusts Omni Den',
        },
      };
      await pumpRoute(tester, engine);
      expect(find.byKey(const ValueKey('tv-pair')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-offline')), findsNothing);
    });

    testWidgets('only a TV that answers on no port is not answering, and '
        'offers Retry', (tester) async {
      final engine = remoteEngine();
      engine.answers['remote.state'] = {
        'ok': false,
        'error': {'type': 'timeout', 'message': 'Lounge TV did not answer'},
      };
      await pumpRoute(tester, engine);
      expect(find.byKey(const ValueKey('tv-pair')), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('tv-power-state'))).data,
        'Not answering',
      );
      expect(find.byKey(const ValueKey('tv-offline')), findsOneWidget);
      expect(find.textContaining('switched off at the wall'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Pair again'), findsNothing);
    });

    testWidgets('its tile and quick sheet say Pair', (tester) async {
      final engine = remoteEngine(device: remoteTv(paired: false))
        ..devices = [
          {...remoteTv(paired: false), 'online': false},
        ];
      await pumpTvApp(tester, engine);
      expect(find.text('Not paired yet'), findsWidgets);
      expect(find.text('Not answering'), findsNothing);
      await tester.longPress(find.byKey(const ValueKey('tile-$tvId')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quick-pair-$tvId')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-card-power-$tvId')), findsNothing);
    });
  });

  group('the quick controls of a TV with only its remote', () {
    testWidgets('give power, volume and the mini remote in one tap', (
      tester,
    ) async {
      final engine = remoteEngine();
      await pumpTvApp(tester, engine);
      await tester.longPress(find.byKey(const ValueKey('tile-$tvId')));
      await tester.pumpAndSettle();
      await tapKey(tester, 'tv-card-power-$tvId');
      await tapKey(tester, 'tv-mini-24');
      await tapKey(tester, 'tv-mini-25');
      await tapKey(tester, 'tv-mini-23');
      await tapKey(tester, 'tv-mute-$tvId');
      expect(argsOf(engine, 'remote.power').single, {'id': tvId, 'on': false});
      expect(
        [for (final a in argsOf(engine, 'remote.key')) a['key']],
        ['volume_up', 'volume_down', 'ok', 'mute'],
      );
      expect(engine.callsOf('tv.key'), isEmpty);
      expect(engine.callsOf('tv.volume'), isEmpty);
    });

    testWidgets('the tile icon wakes it over the remote', (tester) async {
      final engine = remoteEngine(
        device: remoteTv(state: const {'power': 'off'}),
      );
      await pumpTvApp(tester, engine);
      await tapKey(tester, 'tile-power-$tvId');
      expect(argsOf(engine, 'remote.power').single, {'id': tvId, 'on': true});
    });
  });

  group('a TV over ADB only', () {
    late FakeEngine engine;

    setUp(() => engine = tvEngine()..devices = [adbTv()]);

    testWidgets('works as before and offers to pair the remote', (
      tester,
    ) async {
      await pumpRoute(tester, engine);
      expect(find.byKey(const ValueKey('tv-tabs')), findsOneWidget);
      await tapKey(tester, 'key-23');
      expect(argsOf(engine, 'tv.key').single, {'id': tvId, 'key': 'ok'});
      expect(engine.callsOf('remote.key'), isEmpty);
      expect(argsOf(engine, 'tv.apps').first, {
        'id': tvId,
        'filter': 'all',
        'launchableOnly': true,
      });
      final card = find.byKey(const ValueKey('tv-remote-pair-card'));
      await tester.scrollUntilVisible(card, 300, scrollable: remoteScroll());
      expect(find.byKey(const ValueKey('tv-tools')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-adb-card')), findsNothing);
      engine.answerers['remote.pair'] = (args) => args['code'] == null
          ? {
              'ok': true,
              'paired': false,
              'needsCode': true,
              'message': 'Lounge TV shows a code of six letters and digits',
            }
          : {
              'ok': true,
              'paired': true,
              'message':
                  'Lounge TV is paired. Its remote works without '
                  'developer mode',
            };
      await tapKey(tester, 'tv-remote-pair');
      expect(find.text('Pair the remote of Lounge TV'), findsOneWidget);
      await tapKey(tester, 'pair-start');
      expect(argsOf(engine, 'remote.pair').single, {'id': tvId});
      // The same code box as adding a TV by its code.
      await tester.enterText(find.byKey(const ValueKey('pair-code')), 'df5e2a');
      await tester.pump();
      await tapKey(tester, 'pair-send-code');
      expect(argsOf(engine, 'remote.pair').last, {
        'id': tvId,
        'code': 'DF5E2A',
      });
      expect(engine.callsOf('device.pair'), isEmpty);
    });
  });

  group('a TV over ADB with its remote paired too', () {
    late FakeEngine engine;

    setUp(() {
      engine = tvEngine()..devices = [adbTv(remotePaired: true)];
      engine.answers['remote.apps'] = {
        'ok': true,
        'apps': [
          {'id': 'com.netflix.ninja', 'name': 'Netflix'},
        ],
      };
    });

    testWidgets('keys, text, power and apps take the remote, the rest ADB', (
      tester,
    ) async {
      await pumpRoute(tester, engine);
      // State, the key catalog and the tools stay on ADB.
      expect(engine.callsOf('tv.state'), isNotEmpty);
      expect(engine.callsOf('remote.state'), isEmpty);
      expect(engine.callsOf('tv.keys'), isNotEmpty);
      expect(find.byKey(const ValueKey('tv-tabs')), findsOneWidget);
      await tapKey(tester, 'key-23');
      // A key the TV's catalog lacks still goes by the engine's name.
      await openSectionKey(tester, 'tv-more-buttons');
      await tapKey(tester, 'key-89');
      await tapKey(tester, 'tv-header-power');
      await tapKey(tester, 'tv-launch-com.netflix.ninja');
      final box = find.byKey(const ValueKey('tv-text'));
      await tester.ensureVisible(box);
      await tester.enterText(box, 'hello');
      await tapKey(tester, 'tv-text-send');
      expect(argsOf(engine, 'remote.key'), [
        {'id': tvId, 'key': 'ok'},
        {'id': tvId, 'key': 'rewind'},
      ]);
      expect(argsOf(engine, 'remote.power').single, {'id': tvId, 'on': false});
      expect(argsOf(engine, 'remote.launch').single, {
        'id': tvId,
        'app': 'com.netflix.ninja',
      });
      expect(argsOf(engine, 'remote.text').single, {
        'id': tvId,
        'text': 'hello',
      });
      expect(engine.callsOf('tv.key'), isEmpty);
      expect(engine.callsOf('tv.text'), isEmpty);
      // ADB still sets the volume to a level.
      await tester.tap(find.byKey(const ValueKey('tv-volume')));
      await tester.pumpAndSettle();
      expect(engine.callsOf('tv.volume'), hasLength(1));
      final tools = find.byKey(const ValueKey('tv-tools'));
      await tester.scrollUntilVisible(tools, 300, scrollable: remoteScroll());
      expect(find.byKey(const ValueKey('tv-remote-pair-card')), findsNothing);
      expect(find.byKey(const ValueKey('tv-adb-card')), findsNothing);
    });
  });

  test('every remote key has the name the engine takes for its code', () {
    final keys = <RemoteKey>[
      ...RemoteLayout.top,
      RemoteLayout.up,
      RemoteLayout.down,
      RemoteLayout.left,
      RemoteLayout.right,
      RemoteLayout.ok,
      ...RemoteLayout.middle,
      for (final row in RemoteLayout.front) ...row,
      for (final row in RemoteLayout.moreRows) ...row,
      ...RemoteLayout.numbers,
      for (final c in RemoteLayout.colors) c.$1,
      ...RemoteLayout.channels,
      ...RemoteLayout.inputs,
      ...RemoteLayout.more,
      ...RemoteLayout.playback,
      ...RemoteLayout.gamepad,
    ];
    for (final k in keys) {
      final name = engineKeyNames[k.keycode];
      expect(name, isNotNull, reason: '${k.label} (${k.keycode})');
      expect(tvKeyCodes[name], k.keycode, reason: name);
    }
    expect(engineKeyNames[23], 'ok');
    expect(engineKeyNames[19], 'up');
  });
}

Future<void> tapFound(
  WidgetTester tester,
  Finder finder, {
  bool long = false,
}) async {
  // A lazy list builds only what is near the screen.
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  if (long) {
    await tester.longPress(finder);
  } else {
    await tester.tap(finder);
  }
  await tester.pumpAndSettle();
}
