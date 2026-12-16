import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/rules/rule_spec.dart';
import 'package:omniden_app/service/installed_apps.dart';
import 'package:omniden_app/service/permissions.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/automations/phone_words.dart';
import 'package:omniden_app/ui/automations/automations_screen.dart';
import 'package:omniden_app/ui/automations/pickers.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/settings/agent_access.dart';
import 'package:omniden_app/ui/settings/restore_flow.dart';
import 'package:omniden_app/ui/theme.dart';

import 'automations_fixtures.dart' show pumpPage;
import 'fake_engine.dart';

/// A page with nothing on it but a context, for the forms to open over.
Future<BuildContext> _host(WidgetTester tester) async {
  late BuildContext context;
  await tester.pumpWidget(
    MaterialApp(
      theme: omniTheme(),
      home: Scaffold(
        body: Builder(
          builder: (c) {
            context = c;
            return const SizedBox.expand();
          },
        ),
      ),
    ),
  );
  return context;
}

/// Opens [open], lets [fill] change the form, taps Done and returns what
/// the form gave.
Future<T?> _form<T>(
  WidgetTester tester,
  Future<T?> Function(BuildContext context) open, {
  Future<void> Function()? fill,
  bool done = true,
}) async {
  final context = await _host(tester);
  final result = open(context);
  await tester.pumpAndSettle();
  await fill?.call();
  await tester.pumpAndSettle();
  if (done) {
    await tester.tap(find.byKey(const ValueKey('form-done')));
    await tester.pumpAndSettle();
  } else {
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
  }
  return result;
}

Future<void> _segment(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pump();
}

void main() {
  final asked = <String>[];

  setUp(() {
    asked.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(Permissions.channelName),
          (call) async {
            asked.add(call.method);
            return true;
          },
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(Permissions.channelName),
          null,
        );
  });

  group('the newer phone triggers', () {
    test('are listed in their category, each with a form', () {
      final choices = phoneMoreTriggerChoices(phoneMoreCategory, 'pixel');
      expect(
        [for (final c in choices) c.key],
        [
          'pick-phone-alarm',
          'pick-phone-call',
          'pick-phone-media',
          'pick-phone-calendar',
          'pick-phone-shake',
          'pick-phone-facedown',
          'pick-phone-headphones',
          'pick-phone-boot',
          'pick-phone-install',
        ],
      );
      for (final c in choices) {
        expect(c.category, phoneMoreCategory);
        expect(c.onTap, isNotNull, reason: c.key);
      }
    });

    testWidgets('shaken and starting up need no form', (tester) async {
      final choices = {
        for (final c in phoneMoreTriggerChoices('c', 'pixel')) c.key: c,
      };
      final context = await _host(tester);
      for (final (key, event) in [
        ('pick-phone-shake', PhoneMoreKeys.shaken),
        ('pick-phone-boot', PhoneMoreKeys.startedUp),
      ]) {
        final picked = Navigator.of(context).push<Object>(
          MaterialPageRoute(
            builder: (c) => Scaffold(
              body: TextButton(
                key: const ValueKey('pick'),
                onPressed: () => choices[key]!.onTap!(c),
                child: const Text('Pick'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('pick')));
        await tester.pumpAndSettle();
        final t = (await picked)! as OnTrigger;
        expect(t.toJson(), {'on': 'pixel.$event', 'event': true});
      }
    });

    testWidgets('before the alarm takes 1 to 720 minutes', (tester) async {
      final t = await _form<OnTrigger>(
        tester,
        (c) => alarmSoonTriggerForm(c, 'pixel'),
        fill: () async {
          expect(find.text('20'), findsOneWidget);
          await tester.enterText(
            find.byKey(const ValueKey('phone-alarm-minutes')),
            '0',
          );
          await tester.pump();
          expect(find.text('Minutes are 1 to 720'), findsOneWidget);
          await tester.enterText(
            find.byKey(const ValueKey('phone-alarm-minutes')),
            '45',
          );
        },
      );
      expect(t!.toJson(), {
        'on': 'pixel.${PhoneMoreKeys.alarmSoon}',
        'event': true,
        'match': {'minutes': 45},
      });
    });

    testWidgets('a call asks for the phone state once, when first picked', (
      tester,
    ) async {
      final t = await _form<OnTrigger>(
        tester,
        (c) => callTriggerForm(c, 'pixel'),
        fill: () => _segment(tester, 'Ends'),
      );
      expect(asked, ['phoneState']);
      expect(t!.key, PhoneMoreKeys.callEnded);

      // Changed again, it asks nothing.
      final again = await _form<OnTrigger>(
        tester,
        (c) => callTriggerForm(c, 'pixel', t),
        fill: () => _segment(tester, 'Answered'),
      );
      expect(asked, ['phoneState']);
      expect(again!.key, PhoneMoreKeys.callAnswered);
    });

    testWidgets('media keeps the other match keys and an app when typed', (
      tester,
    ) async {
      final current = OnTrigger(
        thing: 'pixel',
        key: PhoneMoreKeys.mediaStarted,
        mode: OnMode.event,
        match: {'package': 'com.old', 'title': 'News'},
      );
      final t = await _form<OnTrigger>(
        tester,
        (c) => mediaTriggerForm(c, 'pixel', current),
        fill: () async {
          await _segment(tester, 'Stops');
          await tester.enterText(
            find.byKey(const ValueKey('phone-media-app')),
            ' com.example.music ',
          );
        },
      );
      expect(t!.toJson(), {
        'on': 'pixel.${PhoneMoreKeys.mediaStopped}',
        'event': true,
        'match': {'title': 'News', 'package': 'com.example.music'},
      });
      // Any app: no match at all.
      final any = await _form<OnTrigger>(
        tester,
        (c) => mediaTriggerForm(c, 'pixel'),
      );
      expect(any!.toJson(), {
        'on': 'pixel.${PhoneMoreKeys.mediaStarted}',
        'event': true,
      });
    });

    testWidgets('a calendar event needs a word of its title', (tester) async {
      final t = await _form<OnTrigger>(
        tester,
        (c) => calendarTriggerForm(c, 'pixel'),
        fill: () async {
          expect(find.text('Type a word from the title'), findsOneWidget);
          await _segment(tester, 'Ends');
          await tester.enterText(
            find.byKey(const ValueKey('phone-calendar-words')),
            'gym',
          );
        },
      );
      expect(asked, ['calendar']);
      expect(t!.toJson(), {
        'on': 'pixel.${PhoneMoreKeys.calendarEnded}',
        'event': true,
        'match': {'words': 'gym'},
      });
      // Too long is no title word either.
      final none = await _form<OnTrigger>(
        tester,
        (c) => calendarTriggerForm(c, 'pixel', t),
        fill: () => tester.enterText(
          find.byKey(const ValueKey('phone-calendar-words')),
          'x' * 61,
        ),
        done: false,
      );
      expect(none, isNull);
    });

    testWidgets('face down and headphones turn on, off or either', (
      tester,
    ) async {
      final down = await _form<OnTrigger>(
        tester,
        (c) => phoneMoreSwitchForm(c, 'pixel', PhoneMoreKeys.faceDown),
        fill: () async {
          expect(find.text('Put face down'), findsOneWidget);
          await _segment(tester, 'Picked up');
        },
      );
      expect(down!.toJson(), {
        'on': 'pixel.${PhoneMoreKeys.faceDown}',
        'change': {'to': false},
      });
      final either = await _form<OnTrigger>(
        tester,
        (c) => phoneMoreSwitchForm(c, 'pixel', PhoneMoreKeys.headphones, down),
        fill: () async {
          expect(find.text('Plugged in'), findsOneWidget);
          await _segment(tester, 'Either');
        },
      );
      expect(either!.toJson(), {
        'on': 'pixel.${PhoneMoreKeys.headphones}',
        'change': <String, Object?>{},
      });
    });

    testWidgets('an app installed or updated, any or one', (tester) async {
      final t = await _form<OnTrigger>(
        tester,
        (c) => installTriggerForm(c, 'pixel'),
        fill: () async {
          await _segment(tester, 'Updated');
          await tester.enterText(
            find.byKey(const ValueKey('phone-install-app')),
            'com.example.app',
          );
        },
      );
      expect(t!.toJson(), {
        'on': 'pixel.${PhoneMoreKeys.appUpdated}',
        'event': true,
        'match': {'package': 'com.example.app'},
      });
    });

    testWidgets('each newer key reopens its own form, any other none', (
      tester,
    ) async {
      final context = await _host(tester);
      for (final (key, title) in [
        (PhoneMoreKeys.alarmSoon, 'Before my next alarm'),
        (PhoneMoreKeys.callRinging, 'A call'),
        (PhoneMoreKeys.mediaStopped, 'Media on this phone'),
        (PhoneMoreKeys.calendarStarted, 'A calendar event'),
        (PhoneMoreKeys.headphones, 'Wired headphones'),
        (PhoneMoreKeys.appInstalled, 'An app'),
      ]) {
        final t = OnTrigger(thing: 'pixel', key: key, mode: OnMode.event);
        final open = editPhoneMoreTrigger(context, 'pixel', t);
        expect(open, isNotNull, reason: key);
        await tester.pumpAndSettle();
        expect(find.text(title), findsWidgets, reason: key);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await open;
      }
      // Reopened, a form asks for no permission again.
      expect(asked, isEmpty);
      expect(
        editPhoneMoreTrigger(
          context,
          'pixel',
          OnTrigger(thing: 'pixel', key: 'battery'),
        ),
        isNull,
      );
    });

    test('the apps on the phone, by name, for Open an app', () async {
      const channel = MethodChannel(InstalledApps.name);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => [
          {'package': 'com.example.music', 'label': 'Music'},
          {'package': '', 'label': 'No package'},
        ],
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      expect(await phoneAppChoices(), [
        (value: 'com.example.music', label: 'Music'),
      ]);
    });
  });

  group('What agents can do', () {
    Future<FakeEngine> pump(
      WidgetTester tester, {
      bool setFails = false,
    }) async {
      final engine = FakeEngine();
      engine.answers['agent.access'] = {'ok': true, 'access': 'read'};
      engine.answerers['agent.access.set'] = (args) => setFails
          ? {
              'ok': false,
              'error': {'type': 'invalid', 'message': 'not now'},
            }
          : {'ok': true, 'access': args['access']};
      engine.onCall = (command, args) {
        if (command == 'agent.access.set' && !setFails) {
          engine.answers['agent.access'] = {
            'ok': true,
            'access': args['access'],
          };
        }
      };
      await tester.pumpWidget(
        ProviderScope(
          overrides: [engineConnectionProvider.overrideWithValue(engine)],
          child: MaterialApp(
            theme: omniTheme(),
            scaffoldMessengerKey: messengerKey,
            home: const Scaffold(body: AgentAccessRow()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return engine;
    }

    testWidgets('shows the level and changes it from its sheet', (
      tester,
    ) async {
      final engine = await pump(tester);
      expect(find.text('Read and suggest'), findsOneWidget);
      expect(agentAccessTitle('setup'), 'Set up everything');
      expect(agentAccessTitle(null), isNull);
      await tester.tap(find.byKey(const ValueKey('settings-agent-access')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('agent-access-user-only')),
        findsOneWidget,
      );
      // The one in use is checked, and picking it again sends nothing.
      await tester.tap(find.byKey(const ValueKey('agent-access-read')));
      await tester.pumpAndSettle();
      expect(engine.callsOf('agent.access.set'), isEmpty);

      await tester.tap(find.byKey(const ValueKey('settings-agent-access')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('agent-access-setup')));
      await tester.pumpAndSettle();
      expect(engine.callsOf('agent.access.set').single.$2, {'access': 'setup'});
      expect(find.text('Set up everything'), findsOneWidget);
    });

    testWidgets('says why when the engine refuses the change', (tester) async {
      final engine = await pump(tester, setFails: true);
      await tester.tap(find.byKey(const ValueKey('settings-agent-access')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('agent-access-setup')));
      await tester.pumpAndSettle();
      expect(engine.callsOf('agent.access.set'), hasLength(1));
      expect(find.textContaining(RegExp('[Nn]ot now')), findsOneWidget);
      expect(find.text('Read and suggest'), findsOneWidget);
    });
  });

  testWidgets('a tab title shrinks rather than break inside a word at 200 % '
      'text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpPage(tester, FakeEngine(), const AutomationsScreen());
    tester.view.physicalSize = const Size(1236, 2800);
    await tester.pumpAndSettle();
    final title = tester.renderObject<RenderParagraph>(
      find.text('Automations').first,
    );
    // One line holds the whole word.
    // The test font draws each letter as a square, so the word never fits
    // on one line here: what shows is that the type shrank for it. With
    // real fonts it then sits on one line (~/scratch/round2/B shots).
    expect(title.text.style!.fontSize, lessThan(OmniText.headline.fontSize!));
    // A title of short words wraps between them instead, at its size.
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: OmniScreenTitle('Up next'))),
    );
    final short = tester.renderObject<RenderParagraph>(find.text('Up next'));
    expect(short.text.style!.fontSize, OmniText.headline.fontSize);
  });

  group('Replace everything', () {
    test('says what a replace removes, in words', () {
      expect(
        replaceWarning({
          'remove': {
            'things': ['a', 'b'],
            'automations': ['c'],
            'drivers': ['d'],
          },
        }),
        'It removes 2 things, 1 automation and 1 driver that are not in the '
        'backup, with their history. This cannot be undone.',
      );
      expect(
        replaceWarning({
          'remove': {
            'rooms': ['r'],
          },
        }),
        startsWith('It removes 1 room that'),
      );
      expect(replaceWarning(const {}), contains('Nothing here is lost'));
    });
  });
}
