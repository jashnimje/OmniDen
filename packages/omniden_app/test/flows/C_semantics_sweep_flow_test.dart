// ignore_for_file: file_names
// Every tab and every main page with a screen reader's semantics tree on,
// on the real app shell and a real engine. Each page goes under another
// page, the home's data changes while it is hidden, a second page comes
// and goes over the first, and the page comes back. A page that lays out
// while hidden used to crash the semantics tree on that next route change
// (see OmniHoldWhileHidden), so a crash anywhere in these pages fails here.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/app.dart';
import 'package:omniden_app/ui/design/design.dart';
import 'package:omniden_app/ui/shell/shell.dart';

import 'C_harness.dart';

const _light = {
  'schemaVersion': 1,
  'id': 'sweep_light',
  'name': 'Sweep light',
  'category': 'lighting',
  'transport': {'type': 'virtual'},
  'capabilities': [
    {
      'id': 'power',
      'type': 'toggle',
      'label': 'Power',
      'command': {'set': 'power', 'value': '{{value}}'},
      'stateJsonPath': r'$.power',
    },
  ],
};

const _sensor = {
  'schemaVersion': 1,
  'id': 'sweep_sensor',
  'name': 'Sweep sensor',
  'category': 'climate',
  'transport': {'type': 'virtual'},
  'capabilities': [
    {
      'id': 'temperature',
      'type': 'sensor',
      'label': 'Temperature',
      'stateJsonPath': r'$.temperature',
    },
  ],
};

/// One device of each kind with a page of its own. The network ones point
/// at a closed port on this machine, so nothing on the LAN is reached.
const _devices = [
  ('desk', 'Desk lamp', 'sweep_light', <String, Object?>{}),
  ('temp', 'Hall temperature', 'sweep_sensor', <String, Object?>{}),
  ('lounge_tv', 'Lounge TV', 'android_tv_adb', _closed),
  ('strip', 'Shelf strip', 'wled', _closed),
  ('speaker', 'Kitchen speaker', 'sonos_upnp', _closed),
  ('plex', 'Plex', 'plex_server', _closed),
  ('board', 'Garage board', 'omniden_board', _closed),
  ('remote', 'Fan remote', 'ir_remote', {'host': 'phone'}),
  ('outside', 'Outside', 'weather', <String, Object?>{}),
  ('door_tag', 'Door tag', 'nfc_tag', <String, Object?>{}),
  ('jade', 'Jade', 'person', <String, Object?>{}),
  ('gym', 'Gym', 'place', <String, Object?>{}),
];
const _closed = {'host': '127.0.0.1', 'port': 9};

/// Builds every node of the semantics tree and reads its data, as a screen
/// reader does, and fails on any error reported since the last step.
void walk(WidgetTester tester, String step) {
  expect(tester.takeException(), isNull, reason: step);
  final owner = RendererBinding.instance.renderViews.first.owner!;
  final root = owner.semanticsOwner!.rootSemanticsNode!;
  var nodes = 0;
  bool visit(SemanticsNode n) {
    nodes++;
    n.getSemanticsData();
    n.visitChildren(visit);
    return true;
  }

  visit(root);
  expect(nodes, greaterThan(5), reason: step);
}

class _Sweep {
  _Sweep(this.tester, this.app);

  final WidgetTester tester;
  final FlowApp app;
  var _changes = 0;

  ShellController get shell =>
      ProviderScope.containerOf(tester.element(find.byType(OmniDenApp)))
          .read(shellControllerProvider);

  NavigatorState get nav => shell.navigators[shell.tab]!.currentState!;

  static Future<_Sweep> open(WidgetTester tester) async {
    final app = FlowApp();
    await app.open(tester);
    for (final m in [_light, _sensor]) {
      await app.call(tester, 'driver.register', {'manifest': m});
    }
    for (final (id, name, driver, extra) in _devices) {
      await app.call(tester, 'device.add', {
        'id': id,
        'name': name,
        'driver': driver,
        ...extra,
      });
    }
    await app.call(tester, 'automation.save', {
      'form': 'rule',
      'trusted': true,
      'spec': {
        'id': 'evening',
        'name': 'Evening',
        'when': [
          {'time': '19:00'},
        ],
        'then': [
          {
            'do': 'desk.power',
            'params': {'value': true},
          },
        ],
      },
    });
    // A phone, so the longer pages scroll.
    await app.pump(tester, size: const Size(412, 915));
    return _Sweep(tester, app);
  }

  /// What the home's data does while a page is hidden: the lamp flips and
  /// is renamed, a thing comes in a new room and the last one goes, and
  /// the automation turns on or off.
  Future<void> change() async {
    final i = _changes++;
    await app.call(tester, 'device.invoke', {
      'id': 'desk',
      'capability': 'power',
      'params': {'value': i.isEven},
    });
    await app.call(tester, 'device.add', {
      'id': 'desk',
      'name': 'Desk lamp $i',
      'driver': 'sweep_light',
      'replace': true,
    });
    await app.call(tester, 'device.add', {
      'id': 'extra_$i',
      'name': 'Extra lamp $i',
      'driver': 'sweep_light',
      'room': 'Room $i',
    });
    if (i > 0) {
      await app.call(tester, 'device.remove', {'id': 'extra_${i - 1}'});
    }
    await app.call(tester, 'automation.enable', {
      'id': 'evening',
      'enabled': i.isEven,
    });
    await settle(tester, rounds: 20);
  }

  Future<void> _cover(String name) async {
    unawaited(
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => ListPage(title: name, children: (_) => [Text(name)]),
        ),
      ),
    );
    await settle(tester, rounds: 30);
  }

  /// Scrolls the page in front part way down, so some of its rows are off
  /// screen as it goes under the next page.
  Future<void> _scrollDown() async {
    for (final e in find.byType(Scrollable).hitTestable().evaluate()) {
      final state = (e as StatefulElement).state as ScrollableState;
      final pos = state.position;
      if (state.widget.axis != Axis.vertical || pos.maxScrollExtent <= 0) {
        continue;
      }
      pos.jumpTo(pos.maxScrollExtent.clamp(0, 400));
      await settle(tester, rounds: 4);
      return;
    }
  }

  Future<void> _pop() async {
    nav.pop();
    await settle(tester, rounds: 40);
  }

  /// [name] goes under a page, the data changes, a second page comes and
  /// goes over the first, and [name] shows again.
  Future<void> hideAndReturn(String name) async {
    walk(tester, name);
    await _scrollDown();
    walk(tester, '$name scrolled');
    await _cover('Over $name');
    await change();
    walk(tester, '$name hidden');
    await _cover('Second over $name');
    await change();
    await _pop();
    walk(tester, 'a page off the one over $name');
    await _pop();
    walk(tester, 'back on $name');
  }

  /// Opens [link] from the shell, as a notification or a search result
  /// does, then hides it and brings it back.
  Future<void> page(ShellLink link) async {
    // An action link's editor answers only when it closes.
    unawaited(shell.open(link));
    await settle(tester, rounds: 40);
    await hideAndReturn(link.location);
  }

  /// [tab]'s root page hidden behind another tab while the data changes.
  Future<void> tabBehindTab(ShellTab tab, ShellTab other) async {
    shell.select(tab);
    await settle(tester, rounds: 30);
    walk(tester, '$tab');
    shell.select(other);
    await settle(tester, rounds: 30);
    await change();
    shell.select(tab);
    await settle(tester, rounds: 40);
    walk(tester, 'back on $tab');
  }

  /// The desk lamp's newest name is on screen, so a page held while
  /// hidden came back with the data that changed under it.
  void expectNewestName() => expect(
    find.textContaining('Desk lamp ${_changes - 1}', findRichText: true),
    findsWidgets,
  );

  Future<void> close() => app.close(tester);
}

Future<void> _sweep(
  WidgetTester tester,
  Future<void> Function(_Sweep s) steps,
) async {
  final semantics = tester.ensureSemantics();
  final s = await _Sweep.open(tester);
  await steps(s);
  await s.close();
  semantics.dispose();
}

void main() {
  testWidgets('every tab, behind another tab and under a page', (tester) async {
    await _sweep(tester, (s) async {
      for (final tab in ShellTab.values) {
        await s.tabBehindTab(
          tab,
          tab == ShellTab.home ? ShellTab.devices : ShellTab.home,
        );
        await s.page(TabLink(tab));
      }
    });
  });

  testWidgets('Home and its pages', (tester) async {
    await _sweep(tester, (s) async {
      for (final link in [
        const ScreenLink(AppScreen.week),
        const SearchLink(),
        const LogbookLink(),
        const EnergyLink(),
        const SecurityLink(),
      ]) {
        await s.page(link);
      }
    });
  });

  testWidgets('Devices and each kind of device page', (tester) async {
    await _sweep(tester, (s) async {
      await s.page(const TabLink(ShellTab.devices));
      for (final (id, _, _, _) in _devices) {
        await s.page(DeviceLink(id));
      }
      await s.page(const DeviceLink('desk'));
      // The page held while hidden shows the name it got meanwhile.
      s.expectNewestName();
      for (final screen in AppScreen.values) {
        if (screen.tab == ShellTab.devices) await s.page(ScreenLink(screen));
      }
      await s.page(const AddLink());
    });
  });

  testWidgets('Automations, an automation and the editor', (tester) async {
    await _sweep(tester, (s) async {
      await s.page(const AutomationLink('evening'));
      await s.page(const NewAutomationLink());
      await s.page(const NewSceneLink());
      await s.page(const ImportLink());
      for (final screen in AppScreen.values) {
        if (screen.tab == ShellTab.automations) {
          await s.page(ScreenLink(screen));
        }
      }
    });
  });

  testWidgets('Settings and its pages', (tester) async {
    await _sweep(tester, (s) async {
      for (final link in [
        for (final screen in AppScreen.values)
          if (screen.tab == ShellTab.settings) ScreenLink(screen),
        const DeveloperLink(),
        const MqttLink(),
        const WebhooksLink(),
        const BackupLink(),
        const PlacesLink(),
      ]) {
        await s.page(link);
      }
    });
  });

  testWidgets('Make, Learn and their pages', (tester) async {
    await _sweep(tester, (s) async {
      for (final link in [
        for (final screen in AppScreen.values)
          if (screen.tab == ShellTab.make) ScreenLink(screen),
        const TrackLink('uno'),
        const LessonLink('uno-06'),
      ]) {
        await s.page(link);
      }
    });
  });
}
