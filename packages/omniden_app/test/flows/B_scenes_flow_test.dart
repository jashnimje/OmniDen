// ignore_for_file: file_names
// Scenes on the real engine: saved from how things are now, run with one
// tap, and Undo putting back what the run changed.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'B_harness.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _set(RealHome home, String id, String cap, Object value) =>
    home.ok('device.invoke', {
      'id': id,
      'capability': cap,
      'params': {'value': value},
    });

/// Opens Automations on its Scenes filter.
Future<void> _scenes(RealHome home) async {
  await home.openTab('Automations');
  if (_key('automation-filters').evaluate().isNotEmpty) {
    await home.tap(
      find.descendant(
        of: _key('automation-filters'),
        matching: find.text('Scenes'),
      ),
    );
  }
}

void main() {
  testWidgets('a scene saved from how things are now runs, and Undo puts '
      'back what it changed', (tester) async {
    final home = await RealHome.open(tester);
    await _set(home, 'lamp', 'power', true);
    await _set(home, 'lamp', 'brightness', 30);
    await home.pumpApp();
    // The capture is offered where scenes list, even before there is one.
    await _scenes(home);
    await home.tapKey('scene-capture');
    await home.tapKey('capture-lamp');
    await tester.enterText(_key('capture-name'), 'Reading');
    await home.settle();
    await home.tapKey('capture-save');
    final scene = ((await home.ok('scene.list'))['scenes'] as List)
        .cast<Map>()
        .singleWhere((s) => s['name'] == 'Reading');
    expect('${scene['actions']}', contains('lamp'));

    // Off by hand, then the scene puts it back as it was saved.
    await _set(home, 'lamp', 'power', false);
    await _scenes(home);
    await home.tapKey('scene-run-${scene['id']}');
    await home.waitFor(find.text('Reading ran'));
    expect((await home.state('lamp'))['power'], isTrue);
    await home.tapUndo();
    await home.waitFor(find.text('Put back Desk lamp'));
    expect((await home.state('lamp'))['power'], isFalse);
  });

  testWidgets('a run that changes nothing offers no Undo', (tester) async {
    final home = await RealHome.open(tester);
    await _set(home, 'lamp', 'power', true);
    await home.ok('scene.save', {
      'id': 'bright',
      'name': 'Bright',
      'trusted': true,
      'actions': [
        {
          'do': 'lamp.power',
          'params': {'value': true},
        },
      ],
    });
    await home.pumpApp();
    await _scenes(home);
    await home.tapKey('scene-run-bright');
    await home.waitFor(find.text('Bright ran'));
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('removing a scene happens at once, and Undo brings it back', (
    tester,
  ) async {
    final home = await RealHome.open(tester);
    await home.ok('scene.save', {
      'id': 'movie',
      'name': 'Movie',
      'trusted': true,
      'actions': [
        {
          'do': 'lamp.brightness',
          'params': {'value': 20},
        },
      ],
    });
    await home.pumpApp();
    await _scenes(home);
    await home.tapKey('scene-movie');
    await home.tapKey('scene-menu');
    await home.tapKey('scene-remove');
    expect(_key('confirm'), findsNothing);
    expect((await home.ok('scene.list'))['scenes'], isEmpty);
    await home.tapUndo();
    expect((await home.ok('scene.list'))['scenes'], hasLength(1));
  });
}
