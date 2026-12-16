import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/automations/automations.dart';

import 'automation_looks_test.dart' show homeWithRun;
import 'automations_fixtures.dart';
import 'fake_engine.dart';
import 'home_devices_test.dart' show pump;

/// A scene run where one step failed still offers Undo, which puts back
/// what the steps that ran changed. The engine keeps only the devices that
/// changed, so the Undo is only of those.
Map<String, Object?> _partRun({bool canUndo = true}) => {
  'ok': true,
  'canUndo': canUndo,
  'runs': [
    {
      'run': 's1',
      'flow': 'movie',
      'outcome': 'failed',
      'startedAt': '2026-12-16T20:00:00Z',
      'nodes': [
        {'node': 'then[0]', 'type': 'do', 'label': 'Desk lamp to 20%'},
        {
          'node': 'then[1]',
          'type': 'do',
          'label': 'Hall bulb off',
          'error': 'the bulb did not answer',
        },
      ],
    },
  ],
};

const _scene = {
  'id': 'movie',
  'name': 'Movie',
  'icon': 'movie',
  'actions': [
    {
      'do': 'desk_lamp.brightness',
      'params': {'value': 20},
    },
    {
      'do': 'hall_bulb.power',
      'params': {'value': false},
    },
  ],
  'enabled': true,
  'approved': true,
};

void main() {
  group('the scenes list and editor', () {
    late FakeEngine engine;

    setUp(() {
      engine = automationsEngine();
      engine.answers['scene.list'] = {
        'ok': true,
        'scenes': [_scene],
      };
      engine.answers['scene.undo'] = {
        'ok': true,
        'message': 'Put back Desk lamp',
      };
    });

    testWidgets('a step that failed still offers Undo of the rest', (
      tester,
    ) async {
      engine.answers['scene.run'] = _partRun();
      await pumpPushed(tester, engine, const ScenesPage());
      await tapKey(tester, 'scene-run-movie');
      expect(
        find.text(
          'Ran Movie, but Hall bulb off failed: the bulb did not answer',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(engine.callsOf('scene.undo').single.$2, {'id': 'movie'});
      expect(find.text('Put back Desk lamp'), findsOneWidget);
    });

    testWidgets('the editor\'s Run offers it too', (tester) async {
      engine.answers['scene.run'] = _partRun();
      await pumpPushed(tester, engine, const SceneEditorPage(id: 'movie'));
      await tapKey(tester, 'scene-run');
      expect(find.textContaining('Ran Movie, but'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
    });

    testWidgets('a run where nothing changed offers no Undo', (tester) async {
      engine.answers['scene.run'] = _partRun(canUndo: false);
      await pumpPushed(tester, engine, const ScenesPage());
      await tapKey(tester, 'scene-run-movie');
      expect(find.textContaining('Ran Movie, but'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
    });
  });

  testWidgets('Home\'s scene tile offers Undo when a step failed', (
    tester,
  ) async {
    final engine = homeWithRun();
    engine.answers['scene.run'] = _partRun();
    await pump(tester, engine);
    await tester.tap(find.byKey(const ValueKey('scene-movie')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Ran Movie, but'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
  });
}
