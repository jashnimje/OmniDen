// ignore_for_file: file_names, avoid_print
// Screenshots of every area B screen on the real engine, with real fonts:
// Automations and its More pages, the rule and scene editors, Home's mode
// and logbook, search, and Settings with each of its pages, at phone and
// tablet size, light and dark, and at 200 % text. Not part of the suite
// (no _test suffix). Each screen also says what overflowed or threw while
// it showed. Run with:
//   flutter test test/flows/B_shots.dart
// The pictures go to ~/scratch/round2/B/, with one contact sheet a size.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/state/device_features.dart';

import 'B_harness.dart';

final _dir = Directory('${Platform.environment['HOME']}/scratch/round2/B');

Future<void> _fonts() async {
  final flutter = Platform.environment['FLUTTER_ROOT'];
  final material = '$flutter/bin/cache/artifacts/material_fonts';
  final fonts = <(String, String)>[
    for (final w in ['Regular', 'Medium', 'Bold'])
      ('Roboto', '$material/Roboto-$w.ttf'),
    for (final w in ['Regular', 'Medium', 'Bold'])
      ('FlutterTest', '$material/Roboto-$w.ttf'),
    ('MaterialIcons', '$material/MaterialIcons-Regular.otf'),
  ];
  final cache = Directory(
    '${Platform.environment['HOME']}/.pub-cache/hosted/pub.dev',
  );
  for (final d in cache.listSync().whereType<Directory>()) {
    if (d.path.contains('material_symbols_icons-')) {
      fonts.add((
        'packages/material_symbols_icons/MaterialSymbolsRounded',
        '${d.path}/lib/fonts/MaterialSymbolsRounded.ttf',
      ));
    }
  }
  final loaders = <String, FontLoader>{};
  for (final (family, path) in fonts) {
    final f = File(path);
    if (!f.existsSync()) continue;
    (loaders[family] ??= FontLoader(
      family,
    )).addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
  }
  for (final l in loaders.values) {
    await l.load();
  }
}

typedef _Variant = ({
  String name,
  Size size,
  double ratio,
  Brightness brightness,
  double text,
});

const _variants = <_Variant>[
  (
    name: 'phone-dark',
    size: Size(1236, 2800),
    ratio: 3,
    brightness: Brightness.dark,
    text: 1,
  ),
  (
    name: 'phone-light',
    size: Size(1236, 2800),
    ratio: 3,
    brightness: Brightness.light,
    text: 1,
  ),
  (
    name: 'phone-dark-200',
    size: Size(1236, 2800),
    ratio: 3,
    brightness: Brightness.dark,
    text: 2,
  ),
  (
    name: 'tablet-dark',
    size: Size(2560, 1600),
    ratio: 2,
    brightness: Brightness.dark,
    text: 1,
  ),
  (
    name: 'tablet-light',
    size: Size(2560, 1600),
    ratio: 2,
    brightness: Brightness.light,
    text: 1,
  ),
];

/// Opens [label] from the tab bar, or the side rail on a wide window.
Future<void> _tab(RealHome h, String label) async {
  for (final bar in ['shell-tabs', 'shell-rail']) {
    final f = find.descendant(
      of: find.byKey(ValueKey(bar)),
      matching: find.text(label),
    );
    if (f.evaluate().isNotEmpty) return h.tap(f);
  }
  throw StateError('no tab $label');
}

/// The screens: a name and how to reach it from a fresh app.
final _screens = <(String, Future<void> Function(RealHome home))>[
  ('automations', (h) => _tab(h, 'Automations')),
  (
    'automations-more',
    (h) async {
      await _tab(h, 'Automations');
      await h.tester.scrollUntilVisible(
        find.byKey(const ValueKey('automations-more')),
        400,
        scrollable: find.byType(Scrollable).first,
      );
    },
  ),
  for (final row in [
    'automations-helpers',
    'automations-saved-values',
    'automations-ideas',
    'automations-removed',
  ])
    (
      row,
      (h) async {
        await _tab(h, 'Automations');
        await h.tapKey(row);
      },
    ),
  (
    'automations-menu',
    (h) async {
      await _tab(h, 'Automations');
      await h.tapKey('automations-menu');
    },
  ),
  (
    'rule-editor',
    (h) async {
      await _tab(h, 'Automations');
      await h.tapKey('automation-evening');
    },
  ),
  (
    'new-automation',
    (h) async {
      await _tab(h, 'Automations');
      await h.tapKey('new-rule');
    },
  ),
  (
    'scene-editor',
    (h) async {
      await _tab(h, 'Automations');
      await h.tapKey('scene-movie');
    },
  ),
  ('home', (h) async {}),
  (
    'logbook',
    (h) async {
      final row = find.byKey(const ValueKey('home-activity-logbook'));
      await h.tester.scrollUntilVisible(
        row,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await h.tap(row);
    },
  ),
  (
    'search',
    (h) async {
      await h.tapKey('open-search');
      await h.tester.enterText(
        find.byKey(const ValueKey('command-bar')),
        'desk',
      );
      await h.settle();
    },
  ),
  ('settings', (h) => _tab(h, 'Settings')),
  for (final row in [
    'settings-houses',
    'settings-rooms',
    'settings-places',
    'settings-home-location',
    'settings-security',
    'settings-alerts',
    'settings-home-setup',
    'settings-appearance',
    'settings-background',
    'settings-shake-scene',
    'settings-tags',
    'settings-home-runs-on',
    'settings-backup',
    'settings-about',
    'settings-agents',
    'settings-mqtt',
    'settings-webhooks',
  ])
    (
      row,
      (h) async {
        await _tab(h, 'Settings');
        final finder = find.byKey(ValueKey(row));
        if (row == 'settings-mqtt' || row == 'settings-webhooks') {
          final more = find.byKey(const ValueKey('settings-connections'));
          await h.tester.scrollUntilVisible(
            more,
            300,
            scrollable: find.byType(Scrollable).first,
          );
          await h.tap(more);
        }
        if (finder.evaluate().isEmpty) {
          await h.tester.scrollUntilVisible(
            finder,
            300,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await h.tap(finder);
      },
    ),
];

Future<void> _seed(RealHome home) async {
  await home.ok('automation.save', {
    'form': 'rule',
    'trusted': true,
    'spec': {
      'id': 'evening',
      'name': 'At 7 pm every day turn on the desk lamp',
      'when': [
        {'time': '19:00'},
      ],
      'onlyIf': [
        {'state': 'door.contact', 'value': false},
      ],
      'then': [
        {
          'do': 'lamp.power',
          'params': {'value': true},
        },
        {
          'do': 'lamp.brightness',
          'params': {'value': 60},
        },
      ],
    },
  });
  await home.ok('automation.save', {
    'form': 'rule',
    'trusted': true,
    'spec': {
      'id': 'bedtime',
      'name': 'Bedtime',
      'enabled': false,
      'when': [
        {
          'time': '23:00',
          'days': ['mon', 'tue', 'wed', 'thu', 'fri'],
        },
      ],
      'then': [
        {
          'do': 'hall.power',
          'params': {'value': false},
        },
      ],
    },
  });
  await home.ok('scene.save', {
    'id': 'movie',
    'name': 'Movie time',
    'trusted': true,
    'actions': [
      {
        'do': 'lamp.brightness',
        'params': {'value': 20},
      },
      {
        'do': 'hall.power',
        'params': {'value': false},
      },
    ],
  });
  await home.ok('room.save', {'name': 'Attic'});
  await home.ok('room.remove', {'id': 'attic'});
  await home.ok('device.invoke', {
    'id': 'lamp',
    'capability': 'power',
    'params': {'value': true},
  });
}

Future<Uint8List> _png(WidgetTester tester) async {
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  // The view's layer is in physical pixels: kept at two per dp.
  final ratio = tester.view.devicePixelRatio;
  final size = view.size * ratio;
  final image = await layer.toImage(Offset.zero & size, pixelRatio: 2 / ratio);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

/// One sheet of every shot of a size, small, to look over at once.
Future<void> _sheet(String name, List<(String, Uint8List)> shots) async {
  const cols = 6;
  const w = 300.0;
  final first = await (await ui.instantiateImageCodec(shots.first.$2))
      .getNextFrame();
  final h = w * first.image.height / first.image.width;
  final rows = (shots.length / cols).ceil();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, cols * w, rows * (h + 24)),
    Paint()..color = const Color(0xFF888888),
  );
  for (final (i, (label, png)) in shots.indexed) {
    final frame = await (await ui.instantiateImageCodec(png)).getNextFrame();
    final x = (i % cols) * w;
    final y = (i ~/ cols) * (h + 24);
    canvas.drawImageRect(
      frame.image,
      Rect.fromLTWH(
        0,
        0,
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      ),
      Rect.fromLTWH(x, y + 24, w - 4, h),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final p = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 14,
          color: Color(0xFF000000),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: w);
    p.paint(canvas, Offset(x + 4, y + 4));
  }
  final image = await recorder.endRecording().toImage(
    (cols * w).toInt(),
    (rows * (h + 24)).toInt(),
  );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File('${_dir.path}/sheet-$name.png')
      .writeAsBytesSync(bytes!.buffer.asUint8List());
}

void main() {
  setUpAll(_fonts);
  final problems = <String>[];
  final sheets = <String, List<(String, Uint8List)>>{};

  tearDownAll(() async {
    _dir.createSync(recursive: true);
    File('${_dir.path}/problems.txt').writeAsStringSync(problems.join('\n'));
    print('${problems.length} problems');
  });

  for (final v in _variants) {
    for (final (screen, open) in _screens) {
      testWidgets('${v.name} $screen', (tester) async {
        final home = await RealHome.open(tester);
        await _seed(home);
        tester.platformDispatcher.textScaleFactorTestValue = v.text;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        tester.view.devicePixelRatio = v.ratio;
        await home.pumpApp(
          size: v.size,
          brightness: v.brightness,
          overrides: [
            deviceFeaturesProvider.overrideWithValue(DeviceFeatures.android),
          ],
        );
        tester.view.devicePixelRatio = v.ratio;
        await home.settle();
        final seen = <String>[];
        final old = FlutterError.onError;
        FlutterError.onError = (d) =>
            seen.add(d.exceptionAsString().split('\n').first);
        try {
          await open(home);
          await home.settle();
        } on Object catch (e) {
          seen.add('could not open: ${'$e'.split('\n').first}');
        } finally {
          FlutterError.onError = old;
        }
        final exception = tester.takeException();
        if (exception != null) seen.add('$exception'.split('\n').first);
        for (final s in seen.toSet()) {
          problems.add('${v.name} $screen: $s');
        }
        await tester.runAsync(() async {
          final png = await _png(tester);
          _dir.createSync(recursive: true);
          File('${_dir.path}/${v.name}-$screen.png').writeAsBytesSync(png);
          (sheets[v.name] ??= []).add((screen, png));
          if (screen == _screens.last.$1) await _sheet(v.name, sheets[v.name]!);
        });
      });
    }
  }
}
