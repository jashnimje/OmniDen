import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/theme.dart';
import 'package:omniden_app/ui/workbench/accessible_wiring.dart';
import 'package:omniden_sim/omniden_sim.dart';

/// A half breadboard's worth of free holes and a few pins.
final _options = <(WireEnd, String)>[
  (const PinEnd('led1', 'anode'), 'LED anode'),
  (const BoardEnd('D9'), 'board pin D9'),
  for (final row in 'abcdefghij'.split(''))
    for (var col = 1; col <= 30; col++) (HoleEnd('$row$col'), 'hole $row$col'),
];

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: omniTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showOmniSheet<WireEnd>(
              context,
              builder: (_) => WirePickList(
                title: 'Wire from',
                subtitle: 'Pick the pin the wire starts at',
                options: _options,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('builds only the rows in view, not all 302', (tester) async {
    await _open(tester);
    final built = find.byType(OmniListRow).evaluate().length;
    expect(built, greaterThan(0));
    expect(built, lessThan(40));
  });

  testWidgets('a search narrows the rows and a tap picks one', (tester) async {
    WireEnd? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: omniTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => picked = await showOmniSheet<WireEnd>(
                context,
                builder: (_) => WirePickList(
                  title: 'Wire from',
                  subtitle: 'Pick the pin the wire starts at',
                  options: _options,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('workbench-a11y-search')),
      'E12',
    );
    await tester.pump();
    expect(find.byType(OmniListRow), findsOneWidget);
    expect(find.text('hole e12'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('workbench-a11y-search')),
      'anode',
    );
    await tester.pump();
    await tester.tap(find.text('LED anode'));
    await tester.pumpAndSettle();
    expect(picked, const PinEnd('led1', 'anode'));
  });
}
