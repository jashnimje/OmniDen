// The part library's tiles and the bench's module labels show each part's
// short name from the simulator's model data, whole, at normal text and at
// 200 %, with the full name in the tooltip and the screen reader's label.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/canvas/sim_colors.dart';
import 'package:omniden_app/ui/simulator/breadboard_layout.dart';
import 'package:omniden_app/ui/simulator/part_art.dart';
import 'package:omniden_app/ui/theme.dart';
import 'package:omniden_app/ui/workbench/part_library.dart';
import 'package:omniden_sim/omniden_sim.dart';

/// A canvas that notes, for each paragraph painted on it, whether it was
/// cut short or broke a line inside a word.
class _Paragraphs implements Canvas {
  final cut = <bool>[];

  @override
  void drawParagraph(ui.Paragraph p, Offset offset) {
    var broken = p.didExceedMaxLines;
    final lines = p.computeLineMetrics();
    for (final l in lines.take(lines.length - 1)) {
      final end = p.getLineBoundary(
        p.getPositionForOffset(Offset(l.left + l.width, l.baseline - 1)),
      );
      final word = p.getWordBoundary(TextPosition(offset: end.end - 1));
      if (word.end > end.end) broken = true;
    }
    cut.add(broken);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Roboto, the phone's own font, under the test font's name, so a name is
/// measured as wide as a phone draws it.
Future<void> _phoneFont() async {
  final root =
      Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;
  for (final family in ['Roboto', 'FlutterTest']) {
    final loader = FontLoader(family);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      final file = File(
        '$root/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf',
      );
      expect(file.existsSync(), isTrue, reason: file.path);
      final bytes = file.readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}

Future<void> _library(WidgetTester tester, double textScale) async {
  // A phone's width, tall enough that every tile is built.
  tester.view.physicalSize = const Size(412, 8000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: omniTheme(),
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(412, 8000),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(body: PartLibrary(onPick: (_) {})),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _tilesFit(WidgetTester tester, double textScale) {
  for (final e in libraryEntries) {
    final name = find.byKey(ValueKey('workbench-part-name-${e.kind}'));
    expect(name, findsOneWidget, reason: e.kind);
    final text = tester.widget<Text>(name);
    expect(text.data, e.shortName, reason: e.kind);
    expect(text.data, partKindById[e.kind]!.shortName, reason: e.kind);
    final p = tester.renderObject<RenderParagraph>(name);
    expect(
      p.didExceedMaxLines,
      isFalse,
      reason: '${e.kind} "${e.shortName}" at ${textScale}x is cut short',
    );
    // No word breaks across a line either.
    final style = p.text.style!;
    for (final word in e.shortName.split(' ')) {
      final w = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: TextDirection.ltr,
        textScaler: p.textScaler,
        maxLines: 1,
      )..layout();
      expect(
        w.width,
        lessThanOrEqualTo(p.constraints.maxWidth),
        reason: '${e.kind} "$word" at ${textScale}x breaks inside the word',
      );
      w.dispose();
    }
    // The full name is in the tooltip and is what a screen reader says.
    final tile = find.ancestor(of: name, matching: find.byType(Tooltip));
    expect(tester.widget<Tooltip>(tile).message, e.name, reason: e.kind);
    expect(
      tester.getSemantics(find.byKey(ValueKey('workbench-part-${e.kind}'))),
      matchesSemantics(label: e.name, isButton: true),
      reason: e.kind,
    );
  }
}

/// The bench's label style, in the phone's font.
final _benchText = OmniText.labelMedium.copyWith(fontFamily: 'Roboto');

void main() {
  setUpAll(_phoneFont);

  test('the library offers every part with its short name', () {
    expect(
      {for (final e in libraryEntries) e.kind},
      {for (final k in partKinds) k.id},
    );
    for (final e in libraryEntries) {
      expect(partKindById[e.kind]!.short, isNotNull, reason: e.kind);
    }
  });

  testWidgets('each tile shows its whole short name at normal text', (
    tester,
  ) async {
    await _library(tester, 1);
    _tilesFit(tester, 1);
  });

  testWidgets('each tile shows its whole short name at 200 % text', (
    tester,
  ) async {
    await _library(tester, 2);
    _tilesFit(tester, 2);
  });

  testWidgets('every part on the bench shows its label whole, and a module '
      'its short name', (tester) async {
    // A bench of one of every part, laid out as the workbench lays it out.
    final parts = [
      for (final k in partKinds)
        '  - {id: ${k.id}1, kind: ${k.id}'
            '${k.id == 'resistor' ? ', props: {ohms: 220}' : ''}}',
    ].join('\n');
    final sim = Simulation.load(
      'format: 1\nboard: uno\nparts:\n$parts\nnets: []\n',
    );
    final layout = BreadboardLayout.of(sim.circuit, sim.wiring);
    // The parts the bench draws as a plain module with its name on it.
    final modules = {
      'relay',
      'relay_module',
      'npn_transistor',
      'hc05',
      'shift_register_74hc595',
      'ds18b20',
      'bme280',
      'touch_pad',
    };
    var checked = 0;
    final cutShort = <String>[];
    for (final place in layout.parts) {
      final canvas = _Paragraphs();
      paintPart(
        canvas,
        place,
        const {},
        SimColors.from(OmniPalette.teal),
        text: _benchText,
      );
      if (canvas.cut.contains(true)) {
        cutShort.add('${place.kind.id} "${place.kind.shortName}"');
      }
      if (modules.contains(place.kind.id)) {
        expect(canvas.cut, isNotEmpty, reason: place.kind.id);
        checked++;
      }
    }
    expect(cutShort, isEmpty, reason: 'labels cut short or broken in a word');
    expect(checked, modules.length);
  });
}
