import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/theme.dart';

/// Each page template, showing [text] in its body.
final _templates = <String, Widget Function(String text)>{
  'TabPage': (t) => TabPage(
    title: 'Tab',
    children: (_) => [Text(t, key: _k)],
  ),
  'ListPage': (t) => ListPage(
    title: 'List',
    children: (_) => [Text(t, key: _k)],
  ),
  'DetailPage': (t) => DetailPage(
    title: 'Detail',
    children: (_) => [Text(t, key: _k)],
  ),
  'FormPage': (t) => FormPage(
    title: 'Form',
    onCommit: () {},
    children: (_) => [Text(t, key: _k)],
  ),
  'EditorPage': (t) => EditorPage(
    title: 'Editor',
    onPrimary: () {},
    children: (_) => [Text(t, key: _k)],
  ),
  'ToolPage': (t) => ToolPage(
    title: 'Tool',
    canvas: (_) => Text(t, key: _k),
  ),
  'StepFlow': (t) => StepFlow(
    title: 'Steps',
    count: 2,
    current: 0,
    onPrimary: () {},
    children: (_) => [Text(t, key: _k)],
  ),
};

const _k = ValueKey('body');

/// [page] as a route's page: hidden when [shown] is false, as a page
/// under another page or a tab not on screen is.
Widget _app(Widget page, {required bool shown}) => MaterialApp(
  theme: omniTheme(),
  home: TickerMode(enabled: shown, child: page),
);

String _text(WidgetTester tester) => tester.widget<Text>(find.byKey(_k)).data!;

void main() {
  for (final MapEntry(key: name, value: page) in _templates.entries) {
    testWidgets('$name holds what it showed while hidden, and shows the '
        'newest the frame after it comes back', (tester) async {
      await tester.pumpWidget(_app(page('one'), shown: true));
      expect(_text(tester), 'one');
      // On screen, new data shows at once.
      await tester.pumpWidget(_app(page('two'), shown: true));
      expect(_text(tester), 'two');
      // Hidden: no new layout, however often the page builds.
      await tester.pumpWidget(_app(page('three'), shown: false));
      await tester.pumpWidget(_app(page('four'), shown: false));
      expect(_text(tester), 'two');
      // Back: as it was for the first frame, the newest in the next.
      await tester.pumpWidget(_app(page('five'), shown: true));
      expect(_text(tester), 'two');
      await tester.pump();
      expect(_text(tester), 'five');
    });
  }
}
