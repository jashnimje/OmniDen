// ignore_for_file: file_names
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/providers.dart' show tvPollProvider;

import '../fake_engine.dart';

import 'package:omniden_app/ui/tv/tv_page.dart';

import '../screen_harness.dart';
import '../tv_fixtures.dart';

/// The TV from the whole app with the test engine: a TV added by the code
/// it shows is paired from its page, then its remote keys press and the
/// text box types on it, keeping anything typed while a text is on its
/// way.
void main() {
  Finder key(String k) => find.byKey(ValueKey(k));

  Future<void> tap(WidgetTester tester, String k) async {
    await tester.ensureVisible(key(k).first);
    await tester.pumpAndSettle();
    await tester.tap(key(k).first);
    await tester.pumpAndSettle();
  }

  FakeEngine remoteTvEngine({required bool Function() paired}) {
    final engine = FakeEngine()
      ..devices = [
        {...tvDevice(), 'driver': 'android_tv_remote'},
      ];
    engine.answerers['remote.state'] = (_) => paired()
        ? {'ok': true, 'power': 'on', 'app': 'com.streambox.tv'}
        : {
            'ok': false,
            'error': {'type': 'needs_user', 'message': 'Pair it first'},
          };
    engine.answers['remote.info'] = {
      'ok': true,
      'kind': 'androidTv',
      'paired': true,
      'can': {'text': true, 'apps': true, 'power': true},
    };
    engine.answers['remote.apps'] = {
      'ok': true,
      'apps': [
        {'package': 'com.streambox.tv', 'label': 'Streambox'},
      ],
    };
    return engine;
  }

  Future<void> openTv(WidgetTester tester, FakeEngine engine) async {
    await pumpApp(
      tester,
      engine,
      overrides: [tvPollProvider.overrideWithValue(const Duration(hours: 1))],
    );
    await openDevicePage(tester, tvId);
  }

  testWidgets('a TV added by its code pairs from its page with the code', (
    tester,
  ) async {
    var paired = false;
    final engine = remoteTvEngine(paired: () => paired);
    engine.answerers['device.pair'] = (args) {
      if (args['code'] == null) {
        return {
          'ok': true,
          'paired': false,
          'needsCode': true,
          'message': 'Lounge TV shows a code of six letters and digits',
        };
      }
      paired = args['code'] == 'DF5E2A';
      return paired
          ? {'ok': true, 'paired': true, 'message': 'Lounge TV is paired'}
          : {
              'ok': true,
              'paired': false,
              'needsCode': true,
              'wrongCode': true,
              'message': 'That code did not match. Check it on the TV',
            };
    };
    await openTv(tester, engine);
    expect(key('tv-pair-first'), findsOneWidget);
    await tap(tester, 'tv-pair');
    await tap(tester, 'pair-start');
    expect(engine.callsOf('device.pair').first.$2, {'id': tvId});
    expect(key('pair-code'), findsOneWidget);

    // A wrong code keeps the box up to try again.
    await tester.enterText(key('pair-code'), '123abc');
    await tester.pumpAndSettle();
    await tap(tester, 'pair-send-code');
    expect(engine.callsOf('device.pair').last.$2['code'], '123ABC');
    expect(paired, isFalse);
    expect(
      find.text('That code did not match. Check it on the TV'),
      findsOneWidget,
    );
    expect(key('pair-code'), findsOneWidget);

    await tester.enterText(key('pair-code'), 'df5e2a');
    await tester.pumpAndSettle();
    await tap(tester, 'pair-send-code');
    expect(engine.callsOf('device.pair').last.$2, {
      'id': tvId,
      'code': 'DF5E2A',
    });
    expect(paired, isTrue);
    await tap(tester, 'pair-done');
    // Paired: the page leaves the pair-first view for the remote.
    await tester.pumpAndSettle();
    expect(key('tv-pair-first'), findsNothing);
    expect(key('key-23'), findsOneWidget);
  });

  testWidgets('the remote presses keys and types, and a second Send while '
      'one is on its way types nothing twice', (tester) async {
    final engine = remoteTvEngine(paired: () => true);
    await openTv(tester, engine);
    expect(key('tv-pair-first'), findsNothing);

    await tap(tester, 'key-23');
    expect(engine.callsOf('remote.key').last.$2['key'], isNotNull);

    await openSectionKey(tester, 'tv-more-buttons');
    final box = key('tv-text');
    await tester.ensureVisible(box);
    await tester.enterText(box, 'stranger things');
    await tester.pumpAndSettle();
    engine.delay = const Duration(milliseconds: 200);
    await tester.tap(key('tv-text-send'));
    await tester.pump(const Duration(milliseconds: 20));
    // A second Send and more typing while the first is on its way.
    await tester.tap(key('tv-text-send'));
    await tester.enterText(box, 'stranger things 2');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(engine.callsOf('remote.text'), hasLength(1));
    expect(engine.callsOf('remote.text').single.$2['text'], 'stranger things');
    expect(engine.callsOf('tv.text'), isEmpty);
    // What was typed after the sent text stays in the box.
    expect(tester.widget<TextField>(box).controller!.text, ' 2');
  });

  testWidgets('the app row reads again once a TV that was asleep answers', (
    tester,
  ) async {
    final engine = remoteTvEngine(paired: () => true);
    var awake = false;
    engine.answerers['remote.apps'] = (_) => awake
        ? {
            'ok': true,
            'apps': [
              {'id': 'com.streambox.tv', 'name': 'Streambox'},
            ],
          }
        : {
            'ok': false,
            'error': {'type': 'timeout', 'message': 'Lounge TV did not answer'},
          };
    await openTv(tester, engine);
    expect(key('tv-app-row'), findsNothing);
    final asked = engine.callsOf('remote.apps').length;

    awake = true;
    engine.eventsOut.add({
      'event': 'device.stateChanged',
      'device': {
        'id': tvId,
        'state': {'power': 'on', 'app': 'com.streambox.tv'},
      },
    });
    await tester.pumpAndSettle();
    expect(engine.callsOf('remote.apps').length, greaterThan(asked));
    expect(key('tv-app-row'), findsOneWidget);
  });

  testWidgets('a TV over ADB that stops letting Omni Den in says to pair, '
      'the same words after every poll', (tester) async {
    final engine = tvEngine();
    await openTv(tester, engine);
    expect(key('tv-offline'), findsNothing);
    engine.eventsOut.add({
      'event': 'device.pollFailed',
      'device': tvId,
      'errorType': 'needs_user',
      'error': 'Pair it first: omni device pair lounge_tv',
    });
    await tester.pumpAndSettle();
    const words =
        'The TV has not let Omni Den in yet. Tap Pair again, then choose '
        'Allow on the TV.';
    expect(find.text(words), findsOneWidget);
    expect(find.textContaining('It may be asleep'), findsNothing);
  });

  testWidgets('a TV with only its remote opened on Apps shows the remote, '
      'never a blank page', (tester) async {
    final engine = remoteTvEngine(paired: () => true);
    await pumpScreen(
      tester,
      engine,
      const TvPage(id: tvId, name: 'Lounge TV', openOn: TvTab.apps),
      overrides: [tvPollProvider.overrideWithValue(const Duration(hours: 1))],
    );
    expect(key('key-23'), findsOneWidget);
  });
}
