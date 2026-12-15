import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/add/add_by_hand_page.dart';
import 'package:omniden_app/ui/add/add_phone_page.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/onboarding/home_setup.dart';
import 'package:omniden_app/ui/settings/alerts_page.dart';
import 'package:omniden_app/ui/settings/away_lighting_page.dart';
import 'package:omniden_app/ui/settings/backup_page.dart';
import 'package:omniden_app/ui/settings/phone_access.dart';
import 'package:omniden_app/ui/settings/security_page.dart';
import 'package:omniden_app/ui/tools/calc/ohms_law_page.dart';

import '../add_flow_test.dart' show drivers;
import '../fake_engine.dart';
import '../home_devices_test.dart' show FakeAccess, household;
import 'golden_harness.dart';

/// Batch 3 of docs/design/ui-system-design.md: the forms, step flows and
/// overlays, in both themes, on a phone. The add form is also drawn at
/// 200 % text, where its bar stacks, and at 900 dp, where it keeps the
/// reading width.

const _modes = {
  'ok': true,
  'mode': 'night',
  'name': 'Night',
  'modes': [
    {'id': 'home', 'name': 'Home', 'builtIn': true},
    {'id': 'away', 'name': 'Away', 'builtIn': true},
    {'id': 'night', 'name': 'Night', 'builtIn': true},
    {'id': 'guests', 'name': 'Guests', 'builtIn': false},
  ],
  'followPresence': true,
};

Map<String, Object?> _security() => {
  'ok': true,
  'house': 'home',
  'state': 'disarmed',
  'words': 'Off',
  'mode': null,
  'trippedBy': null,
  'settings': {
    'sensors': const <Object?>[],
    'entryDelaySeconds': 30,
    'exitDelaySeconds': 60,
    'sirens': const <Object?>[],
    'notify': true,
  },
  'sensorChoices': [
    {
      'ref': 'hall.occupancy',
      'thing': 'hall',
      'name': 'Hall sensor',
      'key': 'occupancy',
      'label': 'Motion',
      'kind': 'motion',
      'trips': true,
    },
  ],
  'sirenChoices': const <Object?>[],
};

const _access = PhoneAccessState(
  batteryUnrestricted: false,
  running: true,
  localNetwork: true,
  localNetworkNeeded: true,
  location: false,
  notifications: true,
  nfc: true,
);

/// A setup at [start] for the home of [engine].
Widget _setup(SetupStep start) => HomeSetupPage(start: start);

/// A button that opens [open], pressed once the page is up.
class _Opener extends StatelessWidget {
  const _Opener(this.open);

  final Future<void> Function(BuildContext context) open;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        key: const ValueKey('golden-open'),
        onPressed: () => open(context),
        child: const Text('Open'),
      ),
    ),
  );
}

Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('golden-open')));
  await tester.pumpAndSettle();
}

typedef _Case = Future<void> Function(
  WidgetTester tester,
  Size size,
  Brightness b,
);

final _cases = <String, _Case>{
  'form-alerts': (tester, size, b) => pumpGoldenScreen(
    tester,
    FakeEngine()
      ..answers['home.mode'] = _modes
      ..answers['alerts.get'] = {'ok': true, 'offline': true, 'battery': true},
    const AlertsPage(),
    size: size,
    brightness: b,
  ),
  'form-backup': (tester, size, b) => pumpGoldenScreen(
    tester,
    FakeEngine()
      ..answers['backup.auto.get'] = {
        'ok': true,
        'on': true,
        'every': 'daily',
        'keep': 14,
        'target': {'kind': 'engine'},
        'last': null,
      },
    const BackupPage(),
    size: size,
    brightness: b,
  ),
  'form-away': (tester, size, b) => pumpGoldenScreen(
    tester,
    household()
      ..answers['awaylight.get'] = {
        'ok': true,
        'enabled': false,
        'lights': ['desk_lamp'],
        'status': 'Off. Turns on when everyone is away',
      }
      ..answers['awaylight.preview'] = {'ok': true, 'actions': const []},
    const AwayLightingPage(),
    size: size,
    brightness: b,
  ),
  'form-phone-setup': (tester, size, b) => pumpGoldenScreen(
    tester,
    FakeEngine(),
    const PhoneAccessPage(),
    size: size,
    brightness: b,
    overrides: [phoneAccessProvider.overrideWithValue(FakeAccess(_access))],
  ),
  'form-security': (tester, size, b) => pumpGoldenScreen(
    tester,
    FakeEngine()..answers['security.get'] = _security(),
    const SecurityPage(),
    size: size,
    brightness: b,
  ),
  'form-ohms': (tester, size, b) => pumpGoldenScreen(
    tester,
    FakeEngine(),
    const OhmsLawPage(),
    size: size,
    brightness: b,
  ),
  'flow-setup-you': (tester, size, b) => pumpGoldenScreen(
    tester,
    FakeEngine(),
    _setup(SetupStep.you),
    size: size,
    brightness: b,
  ),
  'flow-setup-device': (tester, size, b) => pumpGoldenScreen(
    tester,
    FakeEngine()..devices = [],
    _setup(SetupStep.device),
    size: size,
    brightness: b,
  ),
  'flow-setup-automation': (tester, size, b) => pumpGoldenScreen(
    tester,
    FakeEngine()..devices = [],
    _setup(SetupStep.automation),
    size: size,
    brightness: b,
  ),
  'flow-setup-done': (tester, size, b) async {
    await pumpGoldenScreen(
      tester,
      FakeEngine(),
      _setup(SetupStep.automation),
      size: size,
      brightness: b,
    );
    await tester.tap(find.byKey(const ValueKey('step-skip')));
    await tester.pumpAndSettle();
  },
  'flow-add-phone': (tester, size, b) => pumpGoldenScreen(
    tester,
    FakeEngine()..answers['android.find'] = {'ok': true, 'phones': const []},
    const AddPhonePage(),
    size: size,
    brightness: b,
  ),
  'sheet-prompt': (tester, size, b) async {
    await pumpGoldenScreen(
      tester,
      FakeEngine(),
      _Opener(
        (context) => showPromptSheet(
          context,
          title: 'Rename the room',
          label: 'Name',
          initial: 'Den',
          hint: 'Like Study',
        ),
      ),
      size: size,
      brightness: b,
    );
    await _openSheet(tester);
  },
  'sheet-picker-search': (tester, size, b) async {
    await pumpGoldenScreen(
      tester,
      FakeEngine(),
      _Opener(
        (context) => showPickerSheet<int>(
          context,
          title: 'Pick a scene',
          selected: 2,
          addLabel: 'Add a scene',
          sections: [
            PickerSection([
              for (var i = 1; i <= 10; i++)
                PickerItem(value: i, title: 'Scene $i', icon: OmniIcons.scene),
            ]),
          ],
        ),
      ),
      size: size,
      brightness: b,
    );
    await _openSheet(tester);
  },
};

/// The add form, drawn once more where its layout changes.
Future<void> _addForm(
  WidgetTester tester, {
  Size size = phone,
  double textScale = 1,
}) {
  final engine = FakeEngine()..answers['driver.list'] = drivers;
  return pumpGoldenScreen(
    tester,
    engine,
    const AddByHandPage(driver: 'philips_hue_light'),
    size: size,
    textScale: textScale,
  );
}

void main() {
  setUpGoldens();

  for (final MapEntry(key: name, value: run) in _cases.entries) {
    for (final b in Brightness.values) {
      testWidgets('$name, ${b.name}', (tester) async {
        await run(tester, phone, b);
        await expectGolden('${b.name}/$name');
      });
    }
  }

  testWidgets('the add form at 200 % text stacks its bar', (tester) async {
    await _addForm(tester, textScale: 2);
    await expectGolden('dark/form-add-200');
  });

  testWidgets('a step flow at 200 % text stacks its three buttons', (
    tester,
  ) async {
    await pumpGoldenScreen(
      tester,
      household(),
      _setup(SetupStep.home),
      textScale: 2,
    );
    await expectGolden('dark/flow-setup-200');
  });

  testWidgets('the add form at 900 dp keeps the reading width', (tester) async {
    await _addForm(tester, size: medium);
    await expectGolden('wide/form-add-900');
  });

  testWidgets('a step bar whose primary will not fit stacks, the primary '
      'on top, every button one height', (tester) async {
    await pumpGoldenScreen(
      tester,
      household(),
      _setup(SetupStep.home),
      textScale: 1,
    );
    final primary = tester.getRect(
      find.byKey(const ValueKey('setup-home-location')),
    );
    final skip = tester.getRect(find.byKey(const ValueKey('step-skip')));
    final back = tester.getRect(find.byKey(const ValueKey('step-back')));
    expect(primary.height, skip.height);
    expect(back.height, skip.height);
  });
}
