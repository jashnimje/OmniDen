import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/shell/shell.dart';

import 'fake_engine.dart';
import 'shell_test.dart' show shellOf;

/// Decision 5 of docs/design/ui-system-design.md: a full-screen tool has
/// the whole window, so the shell hides its navigation while a tool page
/// is in front, and brings it back when the tool closes.
void main() {
  late FakeEngine engine;

  setUp(() => engine = FakeEngine());

  Widget tool() => ToolPage(
    key: const ValueKey('a-tool'),
    title: 'A tool',
    canvas: (_) => const ColoredBox(color: Colors.transparent),
  );

  Future<void> push(WidgetTester tester, Widget page) async {
    final nav = shellOf(tester).navigators[ShellTab.make]!.currentState!;
    // Not awaited: the route stays open until the test pops it.
    nav.push(MaterialPageRoute<void>(builder: (_) => page));
    await tester.pumpAndSettle();
  }

  testWidgets('a tool page hides the tab bar, and back brings it again', (
    tester,
  ) async {
    await pumpApp(tester, engine);
    await openTab(tester, 'Make');
    expect(find.byKey(const ValueKey('shell-tabs')), findsOneWidget);
    await push(tester, tool());
    expect(find.byKey(const ValueKey('a-tool')), findsOneWidget);
    expect(find.byKey(const ValueKey('shell-tabs')), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shell-tabs')), findsOneWidget);
  });

  testWidgets('a sheet over a tool keeps the bar hidden, and a page '
      'opened from the tool shows it', (tester) async {
    await pumpApp(tester, engine);
    await openTab(tester, 'Make');
    await push(tester, tool());
    final toolContext = tester.element(find.byKey(const ValueKey('a-tool')));
    unawaited(
      showOmniSheet<void>(
        toolContext,
        builder: (_) =>
            const SheetTemplate(title: 'Over the tool', children: _none),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Over the tool'), findsOneWidget);
    expect(find.byKey(const ValueKey('shell-tabs')), findsNothing);
    Navigator.of(toolContext).pop();
    await tester.pumpAndSettle();
    await push(tester, const ListPage(title: 'A page', children: _none));
    expect(find.byKey(const ValueKey('shell-tabs')), findsOneWidget);
  });

  testWidgets('on a wide window a tool page hides the rail too', (
    tester,
  ) async {
    await pumpApp(tester, engine);
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpAndSettle();
    shellOf(tester).select(ShellTab.make);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shell-rail')), findsOneWidget);
    await push(tester, tool());
    expect(find.byKey(const ValueKey('shell-rail')), findsNothing);
  });

  for (final pane in ['detail', 'list']) {
    testWidgets('at 1280 dp a tool opened from the $pane pane of two panes '
        'covers the whole window with the rail hidden', (tester) async {
      await _wideSettings(tester, engine);
      final rooms = find.byKey(const ValueKey('settings-rooms'));
      await tester.tap(rooms);
      await tester.pumpAndSettle();
      final from = pane == 'detail'
          ? tester.element(find.text('Rooms').last)
          : tester.element(rooms);
      // Not awaited: the tool stays open until the test goes back.
      unawaited(ToolPage.open<void>(from, (_) => tool()));
      await tester.pumpAndSettle();
      final shown = find.byKey(const ValueKey('a-tool'));
      expect(shown, findsOneWidget);
      expect(tester.getSize(shown).width, 1280);
      expect(tester.getTopLeft(shown).dx, 0);
      expect(find.byKey(const ValueKey('shell-rail')), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(shown, findsNothing);
      expect(find.byKey(const ValueKey('shell-rail')), findsOneWidget);
      expect(find.byType(OmniTwoPanes), findsOneWidget);
    });
  }

  testWidgets('a long title in the bar shrinks and wraps to two lines '
      'rather than being cut', (tester) async {
    tester.view.physicalSize = const Size(1236, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    const title = 'Drive a buzzer through a transistor';
    await tester.pumpWidget(
      MaterialApp(
        home: ToolPage(
          title: title,
          actions: [
            OmniIconAction(
              icon: OmniIcons.more,
              label: 'More',
              onPressed: () {},
            ),
          ],
          canvas: (_) => const SizedBox(),
        ),
      ),
    );
    final text = find.text(title);
    expect(text, findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(text);
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(tester.widget<Text>(text).maxLines, 2);
  });

  testWidgets('a tool page on a plain route inside a pane is caught', (
    tester,
  ) async {
    await _wideSettings(tester, engine);
    await tester.tap(find.byKey(const ValueKey('settings-rooms')));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('Rooms').last))
        .push(MaterialPageRoute<void>(builder: (_) => tool()));
    await tester.pump();
    expect(tester.takeException(), isAssertionError);
  });
}

List<Widget> _none(BuildContext context) => const [];

/// Settings shows its pages beside the list from 1280 dp, and a tool
/// opened from either pane still takes the whole window.
Future<void> _wideSettings(WidgetTester tester, FakeEngine engine) async {
  await pumpApp(tester, engine);
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  await tester.pumpAndSettle();
  shellOf(tester).select(ShellTab.settings);
  await tester.pumpAndSettle();
  expect(find.byType(OmniTwoPanes), findsOneWidget);
  expect(find.byKey(const ValueKey('shell-rail')), findsOneWidget);
}
