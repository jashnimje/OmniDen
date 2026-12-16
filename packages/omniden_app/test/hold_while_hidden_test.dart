import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/design.dart';

Widget _app({required bool shown, required String text}) => MaterialApp(
  home: TickerMode(
    enabled: shown,
    child: OmniHoldWhileHidden(child: Text(text, key: const ValueKey('t'))),
  ),
);

String _text(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('t'))).data!;

void main() {
  testWidgets('a hidden page keeps what it showed, and takes the new '
      'content the frame after it shows again', (tester) async {
    await tester.pumpWidget(_app(shown: true, text: 'one'));
    expect(_text(tester), 'one');
    // Shown: a change shows at once.
    await tester.pumpWidget(_app(shown: true, text: 'two'));
    expect(_text(tester), 'two');
    // Hidden: held, however often it rebuilds.
    await tester.pumpWidget(_app(shown: false, text: 'three'));
    await tester.pumpWidget(_app(shown: false, text: 'four'));
    expect(_text(tester), 'two');
    // Back on screen: as it was for one frame, then the newest.
    await tester.pumpWidget(_app(shown: true, text: 'five'));
    expect(_text(tester), 'two');
    await tester.pump();
    expect(_text(tester), 'five');
  });

  testWidgets('the first build shows its child even when hidden', (
    tester,
  ) async {
    await tester.pumpWidget(_app(shown: false, text: 'first'));
    expect(_text(tester), 'first');
  });
}
