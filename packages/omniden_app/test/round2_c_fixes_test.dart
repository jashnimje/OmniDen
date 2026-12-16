import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/learn/learn_data.dart';
import 'package:omniden_app/ui/tools/terminal_screen.dart';
import 'package:omniden_app/ui/tools/tool_providers.dart';
import 'package:omniden_app/ui/workbench/program_sheet.dart';
import 'package:omniden_app/ui/workbench/workbench_controller.dart';

import 'fake_engine.dart';
import 'screen_harness.dart';

/// A port whose open waits on [opening], and that keeps every speed set
/// and every send's answer.
class _SlowSource extends TerminalSource {
  final opening = Completer<String?>();
  final bauds = <int>[];
  var isOpen = false;
  String? sendError;
  String? baudError;

  @override
  Future<String?> open(int baud) async {
    final r = await opening.future;
    isOpen = r == null;
    return r;
  }

  @override
  Stream<List<int>> get incoming => const Stream.empty();

  @override
  Stream<String> get ended => const Stream.empty();

  @override
  Future<String?> send(List<int> bytes) async => sendError;

  @override
  bool get hasBaud => true;

  @override
  bool get canReset => false;

  @override
  Future<String?> setBaud(int baud) async {
    // The engine refuses a speed for a port that is not open yet.
    if (!isOpen) return 'The port is not open: open it first.';
    if (baudError != null) return baudError;
    bauds.add(baud);
    return null;
  }

  @override
  Future<String?> reset() async => null;

  @override
  Future<void> close() async {}
}

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  group('the terminal while its port opens', () {
    testWidgets('a speed chosen then is set once the port is open, and '
        'saved', (tester) async {
      final store = MemoryTerminalPrefsStore(const TerminalPrefs(baud: 9600));
      final source = _SlowSource();
      await pumpScreen(
        tester,
        FakeEngine(),
        TerminalScreen(title: 'Board', source: source),
        overrides: [terminalPrefsStoreProvider.overrideWithValue(store)],
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 300));
      Future<void> wait() async {
        // The port's progress bar never settles while it opens.
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await tester.tap(_key('term-settings'));
      await wait();
      await tester.ensureVisible(_key('term-baud-115200'));
      await wait();
      await tester.tap(_key('term-baud-115200'));
      await wait();
      await tester.ensureVisible(_key('term-settings-done'));
      await wait();
      await tester.tap(_key('term-settings-done'));
      await wait();
      expect(store.prefs.baud, 115200);
      // Nothing was sent to a port that is not open, and nothing failed.
      expect(source.bauds, isEmpty);
      expect(_key('term-error'), findsNothing);
      source.opening.complete(null);
      await tester.pumpAndSettle();
      expect(source.bauds, [115200]);
      expect(store.prefs.baud, 115200);
      expect(_key('term-error'), findsNothing);
    });

    testWidgets('a speed chosen then that the port refuses once open says '
        'so and keeps the old speed', (tester) async {
      final store = MemoryTerminalPrefsStore(const TerminalPrefs(baud: 9600));
      final source = _SlowSource()..baudError = 'That speed was refused.';
      await pumpScreen(
        tester,
        FakeEngine(),
        TerminalScreen(title: 'Board', source: source),
        overrides: [terminalPrefsStoreProvider.overrideWithValue(store)],
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 300));
      Future<void> wait() async {
        // The port's progress bar never settles while it opens.
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await tester.tap(_key('term-settings'));
      await wait();
      await tester.ensureVisible(_key('term-baud-115200'));
      await wait();
      await tester.tap(_key('term-baud-115200'));
      await wait();
      await tester.ensureVisible(_key('term-settings-done'));
      await wait();
      await tester.tap(_key('term-settings-done'));
      await wait();
      expect(store.prefs.baud, 115200);
      // Nothing was sent to a port that is not open, and nothing failed.
      expect(source.bauds, isEmpty);
      expect(_key('term-error'), findsNothing);
      source.opening.complete(null);
      await tester.pumpAndSettle();
      expect(source.bauds, isEmpty);
      expect(store.prefs.baud, 9600);
      expect(find.text('That speed was refused.'), findsOneWidget);
    });

    testWidgets('a send that failed then still shows once the port is open', (
      tester,
    ) async {
      final store = MemoryTerminalPrefsStore(
        const TerminalPrefs(saved: [(label: 'Ping', text: 'ping')]),
      );
      final source = _SlowSource()..sendError = 'The port is not open yet.';
      await pumpScreen(
        tester,
        FakeEngine(),
        TerminalScreen(title: 'Board', source: source),
        overrides: [terminalPrefsStoreProvider.overrideWithValue(store)],
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Ping'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('The port is not open yet.'), findsOneWidget);
      source.opening.complete(null);
      await tester.pumpAndSettle();
      expect(find.text('The port is not open yet.'), findsOneWidget);
    });
  });

  testWidgets('the program sheet tries the lessons again from its error', (
    tester,
  ) async {
    final engine = FakeEngine();
    engine.answers['learn.list'] = {
      'ok': false,
      'error': {'type': 'internal', 'message': 'broke'},
    };
    final c = WorkbenchController(client: engine, id: 'c1');
    await pumpScreen(
      tester,
      engine,
      Consumer(
        builder: (context, ref, _) {
          // The Make tab under the workbench watches the lessons too, so
          // the failed load stays until it is tried again.
          ref.watch(learnListProvider);
          return Scaffold(
            body: TextButton(
              key: const ValueKey('open'),
              onPressed: () => showProgramSheet(context, ref, c),
              child: const Text('open'),
            ),
          );
        },
      ),
    );
    await tester.tap(_key('open'));
    await tester.pumpAndSettle();
    expect(_key('workbench-program-lessons-error'), findsOneWidget);
    // Long enough that the provider has stopped trying again by itself.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(seconds: 5));
    }
    engine.answers['learn.list'] = {
      'ok': true,
      'tracks': [
        {
          'id': 'uno',
          'title': 'Uno and Nano',
          'lessons': [
            {'id': 'uno-01', 'track': 'uno', 'number': 1, 'title': 'Blink'},
          ],
        },
      ],
      'next': 'uno-01',
    };
    await tester.tap(
      find.descendant(
        of: _key('workbench-program-lessons-error'),
        matching: find.text('Try again'),
      ),
    );
    await tester.pumpAndSettle();
    expect(_key('workbench-program-lessons-error'), findsNothing);
    expect(_key('workbench-program-lesson-uno-01'), findsOneWidget);
  });
}
