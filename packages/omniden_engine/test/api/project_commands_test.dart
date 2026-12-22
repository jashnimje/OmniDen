@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/projects/zip.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// A board on a USB port that prints [lines] once it opens.
class _Board implements SerialLink {
  _Board(List<String> lines) {
    Timer(const Duration(milliseconds: 50), () {
      for (final l in lines) {
        if (!_out.isClosed) _out.add(utf8.encode('$l\r\n'));
      }
    });
  }

  final _out = StreamController<List<int>>();

  @override
  Stream<List<int>> get input => _out.stream;

  @override
  Future<void> write(List<int> bytes) async {}

  @override
  Future<void> setLines({bool? dtr, bool? rts}) async {}

  @override
  Future<void> setBaud(int baud) async {}

  @override
  Future<void> close() async {
    if (!_out.isClosed) await _out.close();
  }
}

/// Optiboot on an Uno: STK500 v1 over serial, with a 32 KiB flash, as
/// `test/devices/flash/stk500_test.dart` fakes it.
class _Optiboot implements SerialLink {
  final _out = StreamController<List<int>>();
  final flash = Uint8List(32768)..fillRange(0, 32768, 0xFF);
  final _buf = <int>[];
  var _address = 0;

  @override
  Stream<List<int>> get input => _out.stream;

  @override
  Future<void> write(List<int> bytes) async {
    _buf.addAll(bytes);
    while (_buf.isNotEmpty && _buf.contains(0x20)) {
      final cmd = _buf.first;
      final need = switch (cmd) {
        0x30 || 0x50 || 0x51 => 2,
        0x55 => 4,
        0x64 => 5 + 128,
        0x74 => 5,
        _ => 2,
      };
      if (_buf.length < need) return;
      final c = _buf.sublist(0, need);
      _buf.removeRange(0, need);
      switch (cmd) {
        case 0x55:
          _address = (c[1] | (c[2] << 8)) * 2;
          _out.add([0x14, 0x10]);
        case 0x64:
          flash.setRange(_address, _address + 128, c.sublist(4, 4 + 128));
          _out.add([0x14, 0x10]);
        case 0x74:
          _out.add([0x14, ...flash.sublist(_address, _address + 128), 0x10]);
        default:
          _out.add([0x14, 0x10]);
      }
    }
  }

  @override
  Future<void> setLines({bool? dtr, bool? rts}) async {}

  @override
  Future<void> setBaud(int baud) async {}

  @override
  Future<void> close() => _out.close();
}

class _Links implements SerialLinks {
  var lines = <String>['Hello from the Uno.', 'Blink 1', 'Blink 2'];
  final flashed = <_Optiboot>[];

  @override
  Future<List<String>> ports() async => ['usb:2341:0043', 'usb:flash'];

  @override
  Future<SerialLink> open(String path, int baud) async {
    if (path == 'usb:flash') return _Optiboot()..let(flashed.add);
    return _Board(lines);
  }
}

extension<T> on T {
  T let(void Function(T) f) {
    f(this);
    return this;
  }
}

/// A sketch on the interpreter that prints [line] once, for a serial check.
String _prints(String line) =>
    'void setup() { Serial.begin(9600); Serial.println("$line"); }\n'
    'void loop() {}\n';

/// A small JPEG with no metadata, which a project keeps byte for byte.
final _jpeg = img.encodeJpg(img.Image(width: 8, height: 6));

void main() {
  late Directory home;
  late OmniEngine engine;
  late _Links links;

  Future<OmniEngine> open(String dir) => OmniEngine.open(
    home: Directory('${home.path}/$dir'),
    secrets: InMemorySecretStore(),
    mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    serialLinks: links,
  );

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_project');
    links = _Links();
    engine = await open('engine');
  });

  tearDown(() async {
    await engine.close();
    await home.delete(recursive: true);
  });

  Future<Map<String, Object?>> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isTrue, reason: '$command: ${jsonEncode(r)}');
    return r;
  }

  Future<Map<String, Object?>> error(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    final r = await engine.handle(command, args);
    expect(r['ok'], isFalse, reason: '$command: ${jsonEncode(r)}');
    return r['error']! as Map<String, Object?>;
  }

  Map<String, Object?> projectOf(Map<String, Object?> r) =>
      (r['project']! as Map).cast<String, Object?>();

  group('starting a project', () {
    test('blank, on the board used last, with the stage tasks', () async {
      final r = projectOf(await call('project.new', {'board': 'esp32'}));
      expect(r['id'], 'p1');
      expect(r['name'], 'Circuit 1');
      expect(r['boards'], ['esp32']);
      expect(r['targets'], ['sim.interp']);
      expect(r['from'], 'blank');
      expect(r['trusted'], isTrue);
      expect(r['stage'], 'plan');
      expect((r['next'] as Map)['text'], 'Next: write what it is for');
      final tasks = (r['tasks'] as List).cast<Map>();
      expect(tasks.map((t) => t['stage']).toSet(), {
        'plan',
        'breadboard',
        'code',
        'simulate',
        'board',
        'final',
        'done',
      });
      expect((r['stages'] as List).length, 7);
      final log = (r['log'] as List).cast<Map>();
      expect(log.single['text'], 'Started the project');
      // Its circuit is the project's, not a loose one on the workbench.
      expect((await call('sim.list'))['circuits'], isEmpty);
      expect((await call('sim.list', {'all': true}))['circuits'], hasLength(1));
    });

    test('from a lesson: its circuit, code, parts, goal and check', () async {
      final r = projectOf(await call('project.new', {'lesson': 'uno-02'}));
      expect(r['name'], 'Blink and fade your own LED on pin 9');
      expect(r['goal'], startsWith('Wire an LED'));
      expect(r['from'], 'lesson uno-02');
      expect(r['lesson'], 'uno-02');
      expect(r['targets'], ['sim.chip']);
      final req = (r['requirements'] as List).single as Map;
      expect((req['check'] as Map)['kind'], 'pin');
      expect(req['words'], contains('pin D9'));
      expect(req['state'], 'not_run');
      expect(((r['programs'] as List).single as Map)['versions'], 1);
      final code = await call('project.code', {'id': 'p1'});
      expect((code['version'] as Map)['reason'], 'start');
      expect((code['version'] as Map)['source'], contains('analogWrite'));
      expect(
        ((await call('project.show', {'id': 'p1'}))['project'] as Map)['next'],
        {
          'stage': 'plan',
          'text': 'Next: Write the goal and what it must do',
          'task': 't1',
        },
      );
    });

    test('from a workbench circuit, which leaves the loose list', () async {
      final c = await call('sim.new', {'name': 'Porch', 'board': 'uno'});
      final id = (c['circuit'] as Map)['id'];
      await call('sim.program', {'id': id, 'sketch': _prints('hi')});
      final r = projectOf(await call('project.new', {'circuit': id}));
      expect(r['name'], 'Porch');
      expect(r['circuit'], id);
      expect(r['from'], 'circuit $id');
      expect(((r['programs'] as List).single as Map)['versions'], 1);
      expect((await call('sim.list'))['circuits'], isEmpty);
      expect((await error('project.new', {'circuit': id}))['type'], 'exists');
      expect(
        (await error('project.new', {'lesson': 'nope-01'}))['type'],
        'not_found',
      );
    });

    test('from a file, a diagram.json or a sample', () async {
      final made = await call('sim.new', {'lesson': 'uno-02'});
      final text = (await call('sim.save', {
        'id': (made['circuit'] as Map)['id'],
      }))['text'];
      final fromFile = projectOf(
        await call('project.new', {'text': text, 'name': 'From a file'}),
      );
      expect(fromFile['from'], 'file');
      expect(fromFile['name'], 'From a file');
      final sample = projectOf(
        await call('project.new', {
          'text': text,
          'sample': 'blink',
          'sketch': _prints('blink'),
        }),
      );
      expect(sample['from'], 'sample blink');
      expect(((sample['programs'] as List).single as Map)['versions'], 1);
    });
  });

  group('the plan', () {
    test('goal, requirements and checks, with bad checks refused', () async {
      await call('project.new', {'board': 'uno', 'name': 'Greeter'});
      await call('project.update', {
        'id': 'p1',
        'goal': 'Say hello when it starts',
        'licence': 'open_hardware',
      });
      final r = await call('project.require.add', {
        'id': 'p1',
        'text': 'It says hello',
        'check': {
          'kind': 'serial',
          'lines': ['hello'],
        },
      });
      expect(r['requirement'], 'r1');
      final unchecked = await call('project.require.add', {
        'id': 'p1',
        'text': 'It looks tidy',
      });
      final reqs = (projectOf(unchecked)['requirements'] as List).cast<Map>();
      expect(reqs.map((q) => q['state']), ['not_run', 'not_checked']);
      expect(reqs.first['words'], 'It prints "hello"');
      expect(projectOf(unchecked)['licence'], 'open_hardware');
      final bad = await error('project.require.add', {
        'id': 'p1',
        'text': 'x',
        'check': {'kind': 'smell'},
      });
      expect(bad['message'], contains('Must be one of'));
      await call('project.require.set', {
        'id': 'p1',
        'req': 'r2',
        'text': 'It is tidy',
        'check': null,
      });
      await call('project.require.remove', {'id': 'p1', 'req': 'r2'});
      final after = projectOf(await call('project.show', {'id': 'p1'}));
      expect((after['requirements'] as List).length, 1);
      expect(
        (await error('project.require.remove', {
          'id': 'p1',
          'req': 'r2',
        }))['type'],
        'not_found',
      );
      expect(
        (await error('project.update', {
          'id': 'p1',
          'licence': 'mine',
        }))['type'],
        'invalid',
      );
    });
  });

  test('a licence set, or set to none, marks the maker as asked', () async {
    final made = projectOf(await call('project.new', {'board': 'uno'}));
    expect(made['licenceAsked'], isNull);
    final none = projectOf(
      await call('project.update', {'id': 'p1', 'licence': null}),
    );
    expect(none['licence'], isNull);
    expect(none['licenceAsked'], isTrue);
    final named = projectOf(
      await call('project.update', {'id': 'p1', 'licence': 'public_domain'}),
    );
    expect(named['licence'], 'public_domain');
    expect(named['licenceAsked'], isTrue);
    // A name or goal alone asks nothing.
    await call('project.new', {'board': 'uno'});
    final other = projectOf(
      await call('project.update', {'id': 'p2', 'name': 'Other'}),
    );
    expect(other['licenceAsked'], isNull);
  });

  group('tests in the simulator', () {
    test('each check kind passes on code that does it and fails on code '
        'that does not', () async {
      await call('project.new', {'board': 'uno', 'name': 'Checks'});
      final checks = <String, (Map<String, Object?>, String, String)>{
        'serial': (
          {
            'kind': 'serial',
            'lines': ['ready'],
          },
          _prints('ready'),
          _prints('nope'),
        ),
        'plot': (
          {'kind': 'plot', 'value': 'volts', 'min': 3, 'max': 4},
          _prints('volts: 3.3'),
          _prints('volts: 9'),
        ),
        'pin': (
          {
            'kind': 'pin',
            'expect': [
              {'pin': 'D13', 'at_ms': 1000, 'level': 'high'},
            ],
            'prompt': 'The L LED is on',
          },
          'void setup() { pinMode(13, OUTPUT); digitalWrite(13, HIGH); }\n'
              'void loop() {}\n',
          'void setup() { pinMode(13, OUTPUT); }\nvoid loop() {}\n',
        ),
      };
      for (final MapEntry(key: kind, value: (check, good, bad))
          in checks.entries) {
        await call('project.require.add', {
          'id': 'p1',
          'text': 'The $kind check',
          'check': check,
        });
        final req = 'r${checks.keys.toList().indexOf(kind) + 1}';
        await call('project.code.save', {'id': 'p1', 'source': good});
        final pass = await call('project.test', {'id': 'p1', 'req': req});
        expect(pass['passed'], 1, reason: '$kind: ${jsonEncode(pass)}');
        await call('project.code.save', {'id': 'p1', 'source': bad});
        final fail = await call('project.test', {'id': 'p1', 'req': req});
        expect(fail['passed'], 0, reason: kind);
        final why = ((fail['results'] as List).single as Map)['why'];
        expect(why, isA<String>(), reason: kind);
      }
      // A manual check waits for the maker.
      await call('project.require.add', {
        'id': 'p1',
        'text': 'It looks right',
        'check': {'kind': 'manual', 'prompt': 'Look at it'},
      });
      final manual = await call('project.test', {'id': 'p1', 'req': 'r4'});
      final result = (manual['results'] as List).single as Map;
      expect(result['passed'], isNull);
      expect(result['why'], 'Look at it');
    });

    test('a lesson project passes on its own code, and the first full pass '
        'ticks its task, marks the version and logs it once', () async {
      await call('project.new', {'lesson': 'uno-02'});
      final r = await call('project.test', {'id': 'p1'});
      expect(r['passed'], 1, reason: jsonEncode(r['results']));
      expect(r['version'], 1);
      final p = projectOf(r);
      expect(p['passedVersion'], 1);
      expect((p['requirements'] as List).single['state'], 'passed_sim');
      final sim = (p['tasks'] as List).cast<Map>().firstWhere(
        (t) => t['milestone'] == 'sim_pass',
      );
      expect(sim['done'], isNotNull);
      await call('project.test', {'id': 'p1'});
      final log =
          (projectOf(await call('project.show', {'id': 'p1'}))['log'] as List)
              .cast<Map>();
      expect(log.where((e) => e['milestone'] == 'sim_pass'), hasLength(1));
      expect(
        log.firstWhere((e) => e['milestone'] == 'sim_pass')['text'],
        'Every check passed in the simulator on code version 1',
      );
    });

    test('code that first passes while only on the bench is kept as a '
        'version', () async {
      final made = projectOf(await call('project.new', {'board': 'uno'}));
      await call('sim.program', {
        'id': made['circuit'],
        'sketch': _prints('ready'),
      });
      await call('project.require.add', {
        'id': 'p1',
        'text': 'It says ready',
        'check': {
          'kind': 'serial',
          'lines': ['ready'],
        },
      });
      final r = await call('project.test', {'id': 'p1'});
      expect(r['version'], 1);
      final code = await call('project.code', {'id': 'p1'});
      final v = (code['versions'] as List).single as Map;
      expect(v['reason'], 'passed');
      expect(v['passed'], isTrue);
      final req = (projectOf(r)['requirements'] as List).single as Map;
      expect((req['sim'] as Map)['version'], 1);
    });

    test('a run that is not recorded keeps no result', () async {
      await call('project.new', {'lesson': 'uno-02'});
      final r = await call('project.test', {'id': 'p1', 'record': false});
      expect(r['recorded'], isFalse);
      final req = (projectOf(r)['requirements'] as List).single as Map;
      expect(req['sim'], isNull);
    });

    test('no code and no checks say what is missing', () async {
      await call('project.new', {'board': 'uno'});
      expect(
        (await error('project.test', {'id': 'p1'}))['message'],
        contains('no requirement with a check'),
      );
      await call('project.require.add', {
        'id': 'p1',
        'text': 'x',
        'check': {
          'kind': 'serial',
          'lines': ['x'],
        },
      });
      expect(
        (await error('project.test', {'id': 'p1'}))['message'],
        contains('no code yet'),
      );
      expect(
        (await error('project.test', {'id': 'p1', 'version': 4}))['type'],
        'not_found',
      );
    });
  });

  group('tests on the real board', () {
    test('a serial check reads the port, and a meter check takes the '
        'reading', () async {
      await call('project.new', {'lesson': 'uno-01'});
      final r = await call('project.test', {
        'id': 'p1',
        'port': 'usb:2341:0043',
        'seconds': 0.3,
      });
      expect(r['where'], 'board');
      expect(r['passed'], 1, reason: jsonEncode(r['results']));
      final p = projectOf(r);
      expect((p['requirements'] as List).single['board']['passed'], isTrue);
      final board = (p['tasks'] as List).cast<Map>().firstWhere(
        (t) => t['milestone'] == 'board_pass',
      );
      expect(board['done'], isNotNull);
      await call('project.require.add', {
        'id': 'p1',
        'text': 'It runs on 5 V',
        'check': {
          'kind': 'meter',
          'measure': 'volts',
          'between': ['board.5V', 'board.GND'],
          'min': 4.5,
          'max': 5.5,
          'prompt': 'Measure 5V to GND',
        },
      });
      final low = await call('project.test', {
        'id': 'p1',
        'req': 'r2',
        'reading': 3.1,
      });
      expect(low['passed'], 0);
      final ok = await call('project.test', {
        'id': 'p1',
        'req': 'r2',
        'reading': 5.0,
      });
      expect(ok['passed'], 1);
      expect(
        (await error('project.test', {'id': 'p1', 'seen': true}))['message'],
        contains('give req'),
      );
    });
  });

  group('parts, Have and Need', () {
    test('the circuit fills the list, a listed part not placed says so, and '
        'Have and Need follow My parts', () async {
      await call('project.new', {'lesson': 'uno-02'});
      await call('project.part.set', {
        'id': 'p1',
        'kind': 'button',
        'count': 2,
        'price': 0.2,
        'supplier': 'Parts Co',
        'supplierPart': 'BTN-6',
      });
      await call('project.part.set', {
        'id': 'p1',
        'name': '9 V battery clip',
        'price': 0.5,
      });
      Future<Map<String, Map>> rows() async => {
        for (final r
            in ((await call('project.parts', {'id': 'p1'}))['parts'] as List)
                .cast<Map>())
          '${r['kind']}': r,
      };
      var p = await rows();
      expect(p.keys, containsAll(['uno', 'resistor', 'led', 'button']));
      expect(p['led']!['inCircuit'], 1);
      expect(p['button']!['notInCircuit'], isTrue);
      expect(p['button']!['need'], 2);
      expect(p['item:9_v_battery_clip']!['name'], '9 V battery clip');
      // Two buttons on hand: Have. One of two LEDs: still Need.
      await call('parts.set', {'kind': 'button', 'count': 5, 'price': 0.25});
      await call('parts.set', {'kind': 'led', 'count': 0});
      p = await rows();
      expect(p['button']!['status'], 'have');
      expect(p['button']!['price'], 0.2, reason: 'the project price wins');
      expect(p['led']!['status'], 'need');
      await call('parts.set', {'kind': 'led', 'add': 1});
      p = await rows();
      expect(p['led']!['status'], 'have');
      final view = await call('project.parts', {'id': 'p1'});
      expect(view['total'], 0.9);
      expect(view['unpriced'], greaterThan(0));
    });

    test('the order list groups by supplier and exports CSV, and bought adds '
        'to My parts', () async {
      await call('project.new', {'board': 'uno', 'name': 'Order'});
      await call('project.part.set', {
        'id': 'p1',
        'kind': 'led',
        'count': 3,
        'price': 0.1,
        'supplier': 'Parts Co',
        'supplierPart': 'LED-R5',
      });
      await call('project.part.set', {
        'id': 'p1',
        'kind': 'button',
        'count': 1,
        'supplier': 'Shop, Ltd',
      });
      await call('parts.set', {'kind': 'led', 'count': 1});
      await call('parts.set', {'kind': 'uno', 'count': 1});
      final r = await call('project.order', {'id': 'p1'});
      final groups = (r['groups'] as List).cast<Map>();
      expect(groups.map((g) => g['supplier']), ['Parts Co', 'Shop, Ltd']);
      expect((groups.first['items'] as List).single['count'], 2);
      expect(groups.first['total'], 0.2);
      expect(
        r['csv'],
        'Supplier,Part number,Quantity,Description\r\n'
        'Parts Co,LED-R5,2,LED\r\n'
        '"Shop, Ltd",,1,Push button\r\n',
      );
      final one = await call('project.order', {
        'id': 'p1',
        'supplier': 'Parts Co',
      });
      expect(
        one['csv'],
        'Part number,Quantity,Description\r\nLED-R5,2,LED\r\n',
      );
      await call('project.bought', {
        'id': 'p1',
        'kinds': ['led'],
      });
      final stock = {
        for (final s
            in ((await call('parts.list'))['parts'] as List).cast<Map>())
          s['kind']: s,
      };
      expect(stock['led']!['count'], 3);
      expect(stock['led']!['supplier'], 'Parts Co');
      expect(stock['button'], isNull);
      await call('project.bought', {'id': 'p1'});
      final after = await call('project.order', {'id': 'p1'});
      expect(after['groups'], isEmpty);
    });
  });

  group('code versions', () {
    test('numbered, never written over, and the same code saves nothing '
        'new', () async {
      await call('project.new', {'board': 'uno'});
      final v1 = await call('project.code.save', {
        'id': 'p1',
        'source': _prints('a'),
        'label': 'First',
      });
      expect((v1['version'] as Map)['number'], 1);
      final again = await call('project.code.save', {
        'id': 'p1',
        'source': _prints('a'),
      });
      expect(again['same'], isTrue);
      final v2 = await call('project.code.save', {
        'id': 'p1',
        'source': _prints('b'),
      });
      expect((v2['version'] as Map)['number'], 2);
      final list = await call('project.code', {'id': 'p1', 'version': 1});
      expect((list['versions'] as List).length, 2);
      expect((list['version'] as Map)['source'], _prints('a'));
      // The latest version is what the bench runs.
      final c = projectOf(v2)['circuit'];
      final shown = await call('sim.show', {'id': c});
      expect(
        ((shown['circuit'] as Map)['program'] as Map)['sketch'],
        _prints('b'),
      );
      await call('project.code.use', {'id': 'p1', 'version': 1});
      final back = await call('sim.show', {'id': c});
      expect(
        ((back['circuit'] as Map)['program'] as Map)['sketch'],
        _prints('a'),
      );
      // Saving from the bench takes the bench's code.
      final fromBench = await call('project.code.save', {'id': 'p1'});
      expect(fromBench['same'], isFalse);
      expect((fromBench['version'] as Map)['number'], 3);
      final v3 = await call('project.code', {'id': 'p1', 'version': 3});
      expect((v3['version'] as Map)['source'], _prints('a'));
    });

    test('flashing writes the lesson program, marks the version on the board '
        'and ticks the task', () async {
      await call('project.new', {'lesson': 'uno-01'});
      final r = await call('project.flash', {'id': 'p1', 'port': 'usb:flash'});
      expect(r['version'], 1);
      expect(links.flashed, hasLength(1));
      expect(links.flashed.single.flash.take(4), isNot(everyElement(0xFF)));
      final p = projectOf(r);
      expect(p['boardVersion'], 1);
      final task = (p['tasks'] as List).cast<Map>().firstWhere(
        (t) => t['milestone'] == 'flash',
      );
      expect(task['done'], isNotNull);
      final code = await call('project.code', {'id': 'p1'});
      expect((code['versions'] as List).single['onBoard'], isTrue);
      // Edited code needs its HEX, and a board with no flasher says so.
      await call('project.code.save', {'id': 'p1', 'source': _prints('x')});
      expect(
        (await error('project.flash', {
          'id': 'p1',
          'port': 'usb:flash',
        }))['message'],
        contains('needs compiling first'),
      );
      await call('project.update', {
        'id': 'p1',
        'boards': ['esp32'],
      });
      expect(
        (await error('project.flash', {
          'id': 'p1',
          'port': 'usb:flash',
        }))['type'],
        'unsupported',
      );
    });
  });

  group('tasks, the log and photos', () {
    test('tasks tick, move stage and drive the next step', () async {
      await call('project.new', {'board': 'uno', 'goal': 'A clock'});
      var p = projectOf(await call('project.show', {'id': 'p1'}));
      expect((p['next'] as Map)['task'], 't1');
      await call('project.task.set', {'id': 'p1', 'task': 't1', 'done': true});
      await call('project.task.set', {'id': 'p1', 'task': 't2', 'done': true});
      p = projectOf(await call('project.show', {'id': 'p1'}));
      expect(p['stage'], 'breadboard');
      final added = await call('project.task.add', {
        'id': 'p1',
        'text': 'Buy a case',
        'stage': 'plan',
      });
      expect(added['task'], 't10');
      expect((projectOf(added)['next'] as Map)['text'], 'Next: Buy a case');
      await call('project.task.set', {
        'id': 'p1',
        'task': 't10',
        'stage': 'final',
        'text': 'Buy a box',
      });
      await call('project.task.remove', {'id': 'p1', 'task': 't10'});
      final again = await call('project.task.add', {'id': 'p1', 'text': 'x'});
      expect(again['task'], 't11', reason: 'a removed id is never reused');
      expect(
        (await error('project.task.add', {
          'id': 'p1',
          'text': 'x',
          'stage': 'nap',
        }))['type'],
        'invalid',
      );
    });

    test('a photo from a phone is shrunk, turned upright and loses its '
        'location before it is kept', () async {
      await call('project.new', {'board': 'uno'});
      final shot = img.Image(width: 4032, height: 3024);
      shot.exif.imageIfd.orientation = 6;
      shot.exif.gpsIfd.setGpsLocation(latitude: 12.97, longitude: 77.59);
      final ph = await call('project.photo.add', {
        'id': 'p1',
        'entry': 'l1',
        'data': base64Encode(img.encodeJpg(shot)),
      });
      final got = await call('project.photo', {
        'id': 'p1',
        'photo': ph['photo'],
      });
      final kept = img.decodeJpg(base64Decode('${got['data']}'))!;
      expect((kept.width, kept.height), (1536, 2048));
      expect(kept.exif.gpsIfd.hasGPSLatitude, isFalse);
      expect(kept.exif.imageIfd.hasOrientation, isFalse);
      expect(got['bytes'], lessThan(img.encodeJpg(shot).length));
    });

    test('a log entry takes photos, kept as files and readable back', () async {
      await call('project.new', {'board': 'uno'});
      final e = await call('project.log.add', {'id': 'p1', 'text': 'Wired it'});
      expect(e['entry'], 'l2');
      final ph = await call('project.photo.add', {
        'id': 'p1',
        'entry': 'l2',
        'data': base64Encode(_jpeg),
        'caption': 'The bench',
      });
      expect(ph['photo'], 'ph1');
      final file = File('${home.path}/engine/projects/p1/photos/ph1.jpg');
      expect(file.readAsBytesSync(), _jpeg);
      final got = await call('project.photo', {'id': 'p1', 'photo': 'ph1'});
      expect(base64Decode('${got['data']}'), _jpeg);
      expect(got['caption'], 'The bench');
      expect(projectOf(ph)['photoBytes'], _jpeg.length);
      expect(
        (await error('project.photo.add', {
          'id': 'p1',
          'entry': 'l2',
          'data': base64Encode(utf8.encode('not a photo')),
        }))['message'],
        contains('cannot read'),
      );
      await call('project.log.set', {
        'id': 'p1',
        'entry': 'l2',
        'text': 'Wired',
      });
      await call('project.photo.remove', {'id': 'p1', 'photo': 'ph1'});
      expect(file.existsSync(), isFalse);
      await call('project.log.remove', {'id': 'p1', 'entry': 'l2'});
      final log =
          (projectOf(await call('project.show', {'id': 'p1'}))['log'] as List)
              .cast<Map>();
      expect(log.map((x) => x['id']), ['l1']);
    });
  });

  group('circuit versions', () {
    test('a named version is kept, and going back keeps the present as a '
        'version first', () async {
      await call('project.new', {'lesson': 'uno-02'});
      final p = projectOf(
        await call('project.circuit.save', {'id': 'p1', 'name': 'Two parts'}),
      );
      final c1 = p['circuit'];
      await call('sim.delete', {
        'id': c1,
        'parts': ['led1'],
      });
      final r = await call('project.circuit.restore', {
        'id': 'p1',
        'version': 1,
      });
      final after = projectOf(r);
      expect(after['circuit'], isNot(c1));
      expect(
        (after['circuitVersions'] as List).map((v) => (v as Map)['name']),
        ['Two parts', 'Before going back to version 1'],
      );
      final parts =
          ((await call('sim.show', {'id': after['circuit']}))['circuit']
                  as Map)['doc']
              as Map;
      expect((parts['parts'] as List).length, 2);
      expect((await call('sim.list'))['circuits'], isEmpty);
    });
  });

  group('home integration', () {
    test('the plan puts the LED on its pin through its resistor', () async {
      await call('project.new', {'lesson': 'uno-02'});
      final r = await call('project.home', {'id': 'p1'});
      expect(r['firmware'], isTrue);
      expect(r['boardPins'], {
        'red_led': {'pin': 9, 'mode': 'out', 'kind': 'led'},
      });
      expect((r['left'] as List), isEmpty);
      expect(r['suggestions'], isEmpty, reason: 'no board in the home yet');
    });

    Future<void> addLamp() async {
      await call('driver.register', {
        'manifest': {
          'schemaVersion': 1,
          'id': 'test_light',
          'name': 'Test light',
          'category': 'light',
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
        },
      });
      await call('device.add', {
        'id': 'lamp',
        'name': 'Lamp',
        'driver': 'test_light',
      });
    }

    test('once it joins the home, each behaviour requirement is offered as '
        'an automation: from its check, and from its words', () async {
      await addLamp();
      await call('project.new', {'lesson': 'uno-06'});
      await call('project.require.add', {
        'id': 'p1',
        'text': 'at 7 pm turn on Lamp',
      });
      await call('project.require.add', {'id': 'p1', 'text': 'It fits a box'});
      final linked = await call('project.home.link', {
        'id': 'p1',
        'device': 'lamp',
      });
      expect((linked['project'] as Map)['homeDevice'], 'lamp');
      final plan = await call('project.home', {'id': 'p1'});
      final pins = (plan['boardPins'] as Map).cast<String, Object?>();
      final button = pins.entries
          .firstWhere((e) => (e.value as Map)['kind'] == 'button')
          .key;
      final led = pins.entries
          .firstWhere((e) => (e.value as Map)['kind'] == 'led')
          .key;
      final offered = (plan['suggestions'] as List).cast<Map>();
      expect(offered.map((s) => s['requirement']), ['r1', 'r2']);
      final fromCheck = offered.first;
      expect(fromCheck['from'], 'check');
      expect(fromCheck['kind'], 'project');
      expect('${fromCheck['id']}', matches(RegExp(r'^sg_[0-9a-f]{12}$')));
      expect(fromCheck['spec'], {
        'name': 'It does what the lesson asks: A button turns the LED on',
        'when': [
          {
            'on': 'lamp.$button',
            'change': {'to': true},
          },
        ],
        'then': [
          {
            'do': 'lamp.$led',
            'params': {'value': true},
          },
        ],
      });
      expect(fromCheck['sentence'], isNotEmpty);
      final fromWords = offered[1];
      expect(fromWords['from'], 'words');
      expect((fromWords['spec'] as Map)['name'], 'at 7 pm turn on Lamp');
      expect(
        jsonEncode((fromWords['spec'] as Map)['then']),
        contains('lamp.power'),
      );
      // Not now puts one away for good, as it does a habit.
      await call('suggest.dismiss', {'id': fromWords['id']});
      final after = await call('project.home', {'id': 'p1'});
      expect(
        (after['suggestions'] as List).map((s) => (s as Map)['requirement']),
        ['r1'],
      );
    });

    test('a rule the home already runs is not offered again', () async {
      await addLamp();
      await call('project.new', {'board': 'uno'});
      await call('project.require.add', {
        'id': 'p1',
        'text': 'at 7 pm turn on Lamp',
      });
      await call('project.home.link', {'id': 'p1', 'device': 'lamp'});
      final offered =
          ((await call('project.home', {'id': 'p1'}))['suggestions'] as List)
              .cast<Map>();
      expect(offered, hasLength(1));
      final saved = await call('automation.save', {
        'form': 'rule',
        'spec': offered.single['spec'],
      });
      expect(saved['ok'], isTrue);
      final again = await call('project.home', {'id': 'p1'});
      expect(again['suggestions'], isEmpty);
    });
  });

  group('export and import', () {
    test('a zip with every file, that imports untrusted, and exports the same '
        'again', () async {
      await call('project.new', {'lesson': 'uno-02'});
      await call('project.code.save', {'id': 'p1', 'source': _prints('two')});
      await call('project.log.add', {'id': 'p1', 'text': 'Soldered it'});
      final last =
          (projectOf(await call('project.show', {'id': 'p1'}))['log'] as List)
                  .last
              as Map;
      await call('project.photo.add', {
        'id': 'p1',
        'entry': last['id'],
        'data': base64Encode(_jpeg),
      });
      final out = await call('project.export', {'id': 'p1'});
      final files = {
        for (final e in readZip(base64Decode('${out['data']}'))) e.path: e,
      };
      const dir = 'blink_and_fade_your_own_led_on_pin_9';
      expect(
        files.keys,
        containsAll([
          '$dir/project.json',
          '$dir/README.md',
          '$dir/circuit.json',
          '$dir/diagram.json',
          '$dir/code/version_01/version_01.ino',
          '$dir/code/version_02/version_02.ino',
          '$dir/log.md',
          '$dir/photos/ph1.jpg',
          '$dir/parts.csv',
          '$dir/order.csv',
        ]),
      );
      expect(files['$dir/README.md']!.text, contains('## What it must do'));
      expect(
        files['$dir/log.md']!.text,
        contains('![ph1.jpg](photos/ph1.jpg)'),
      );
      final imported = projectOf(
        await call('project.import', {'data': out['data']}),
      );
      expect(imported['id'], 'p2');
      expect(imported['trusted'], isFalse);
      expect(((imported['programs'] as List).single as Map)['versions'], 2);
      // Untrusted: no check runs and nothing is flashed.
      expect((await error('project.test', {'id': 'p2'}))['type'], 'needs_user');
      await call('project.trust', {'id': 'p2'});
      final again = await call('project.export', {'id': 'p2'});
      final second = {
        for (final e in readZip(base64Decode('${again['data']}')))
          e.path: e.text,
      };
      expect(second, {
        for (final MapEntry(:key, :value) in files.entries) key: value.text,
      });
      expect(
        (await error('project.import', {
          'data': base64Encode([1, 2, 3]),
        }))['type'],
        'invalid',
      );
    });

    test('into a folder, never over a file there', () async {
      await call('project.new', {'board': 'uno', 'name': 'Desk lamp'});
      final to = Directory('${home.path}/out')..createSync();
      final r = await call('project.export', {'id': 'p1', 'to': to.path});
      expect(File('${to.path}/desk_lamp.zip').existsSync(), isTrue);
      expect(r['file'], '${to.path}/desk_lamp.zip');
      expect(
        (await error('project.export', {'id': 'p1', 'to': to.path}))['type'],
        'exists',
      );
      final back = await call('project.import', {'path': r['file']});
      expect(projectOf(back)['name'], 'Desk lamp');
    });
  });

  group('the list and removing', () {
    test(
      'the one touched last leads, and removing keeps its circuit',
      () async {
        await call('project.new', {'board': 'uno', 'name': 'One'});
        await call('project.new', {'board': 'uno', 'name': 'Two'});
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        await call('project.log.add', {'id': 'p1', 'text': 'Back on it'});
        final list = await call('project.list');
        expect(list['last'], 'p1');
        expect((list['projects'] as List).map((p) => (p as Map)['name']), [
          'One',
          'Two',
        ]);
        final c = projectOf(
          await call('project.show', {'id': 'p1'}),
        )['circuit'];
        final r = await call('project.remove', {'id': 'p1'});
        expect(r['circuit'], c);
        final loose = (await call('sim.list'))['circuits'] as List;
        expect(loose.map((x) => (x as Map)['id']), [c]);
        expect(
          (await error('project.show', {'id': 'p1'}))['type'],
          'not_found',
        );
      },
    );
  });

  group('My parts', () {
    test('counts, prices, kinds and a part of your own', () async {
      expect((await call('parts.list'))['parts'], isEmpty);
      final kinds = ((await call('parts.kinds'))['kinds'] as List).cast<Map>();
      expect(kinds.map((k) => k['kind']), containsAll(['led', 'uno', 'pir']));
      await call('parts.set', {'kind': 'led', 'count': 10, 'price': 0.05});
      await call('parts.set', {'kind': 'led', 'add': -3});
      await call('parts.set', {
        'name': 'Hook-up wire',
        'count': 1,
        'supplier': 'Shop',
      });
      final r = await call('parts.list');
      final parts = (r['parts'] as List).cast<Map>();
      expect(parts.map((p) => [p['kind'], p['count']]), [
        ['item:hook_up_wire', 1],
        ['led', 7],
      ]);
      expect(parts.first['name'], 'Hook-up wire');
      expect(r['value'], 0.35);
      expect(
        (await error('parts.set', {'kind': 'flux_capacitor'}))['type'],
        'not_found',
      );
      expect(
        (await error('parts.set', {'kind': 'led', 'count': -1}))['type'],
        'invalid',
      );
      await call('parts.remove', {'kind': 'led'});
      expect(
        (await error('parts.remove', {'kind': 'led'}))['type'],
        'not_found',
      );
    });

    test('lessons read it as their kit, both ways', () async {
      await call('parts.set', {'kind': 'led', 'count': 4, 'price': 0.1});
      final have = (await call('learn.kit'))['have'];
      expect(have, ['led']);
      await call('learn.kit', {
        'missing': ['led'],
        'have': ['button'],
      });
      final parts = {
        for (final p
            in ((await call('parts.list'))['parts'] as List).cast<Map>())
          p['kind']: p,
      };
      expect(parts['led']!['count'], 0);
      expect(parts['led']!['price'], 0.1, reason: 'the price stays');
      expect(parts['button']!['count'], 1);
      final shown = await call('learn.show', {'id': 'uno-06'});
      final marks = {
        for (final p in ((shown['lesson'] as Map)['parts'] as List).cast<Map>())
          p['kind']: p['have'],
      };
      expect(marks['button'], isTrue);
      expect(marks['led'], isFalse);
    });
  });

  group('backup', () {
    test('a restore brings back every project, its versions and photos, and '
        'My parts', () async {
      await call('project.new', {'lesson': 'uno-02'});
      await call('project.code.save', {'id': 'p1', 'source': _prints('v2')});
      await call('project.log.add', {'id': 'p1', 'text': 'Photo time'});
      await call('project.photo.add', {
        'id': 'p1',
        'entry': 'l3',
        'data': base64Encode(_jpeg),
      });
      await call('parts.set', {'kind': 'led', 'count': 6, 'supplier': 'Co'});
      final backup = (await call('config.export'))['backup'] as Map;
      expect((backup['projects'] as List).single['photos'], {
        'ph1.jpg': base64Encode(_jpeg),
      });
      final light =
          (await call('config.export', {'photos': false}))['backup'] as Map;
      expect((light['projects'] as List).single['photos'], isNull);

      final other = await open('other');
      try {
        final r = await other.handle('config.import', {
          'backup': backup,
          'mode': 'replace',
        });
        expect(r['ok'], isTrue, reason: jsonEncode(r));
        final p = await other.handle('project.show', {'id': 'p1'});
        expect(p['ok'], isTrue, reason: jsonEncode(p));
        final project = (p['project'] as Map).cast<String, Object?>();
        expect(((project['programs'] as List).single as Map)['versions'], 2);
        final circuit = await other.handle('sim.show', {
          'id': project['circuit'],
        });
        expect(circuit['ok'], isTrue);
        final photo = await other.handle('project.photo', {
          'id': 'p1',
          'photo': 'ph1',
        });
        expect(base64Decode('${photo['data']}'), _jpeg);
        final parts = await other.handle('parts.list', const {});
        expect((parts['parts'] as List).single['supplier'], 'Co');
        // A dry run of a merge changes nothing.
        final dry = await other.handle('config.import', {
          'backup': backup,
          'dryRun': true,
        });
        expect(dry['ok'], isTrue);
        expect(
          ((await other.handle('project.list', const {}))['projects'] as List)
              .length,
          1,
        );
      } finally {
        await other.close();
      }
    });

    test('a merge into a home with its own p1 keeps both', () async {
      await call('project.new', {'board': 'uno', 'name': 'From the backup'});
      final backup = (await call('config.export'))['backup'] as Map;
      final other = await open('other');
      try {
        // Ids count up in each home, so this p1 is made at another time.
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        final own = await other.handle('project.new', {
          'board': 'uno',
          'name': 'Mine',
        });
        expect((own['project'] as Map)['id'], 'p1');
        final r = await other.handle('config.import', {'backup': backup});
        expect(r['ok'], isTrue, reason: jsonEncode(r));
        final list = await other.handle('project.list', const {});
        final names = {
          for (final p in (list['projects'] as List).cast<Map>())
            p['id']: p['name'],
        };
        expect(names, {'p1': 'Mine', 'p2': 'From the backup'});
      } finally {
        await other.close();
      }
    });

    test(
      'a broken projects section is refused before anything changes',
      () async {
        final backup = (await call('config.export'))['backup'] as Map;
        final bad = {
          ...backup,
          'projects': [
            {'project': 'x'},
          ],
        };
        final r = await error('config.import', {'backup': bad});
        expect(r['message'], contains('projects[0]'));
      },
    );
  });

  group('agents', () {
    Future<Map<String, Object?>> asAgent(
      String command,
      Map<String, Object?> args,
    ) => engine.handle('agent.call', {'command': command, 'args': args});

    test('may read and test without saving at read, make and edit at setup, '
        'and never remove, trust, flash or export', () async {
      await call('project.new', {'lesson': 'uno-02'});
      expect((await asAgent('project.show', {'id': 'p1'}))['ok'], isTrue);
      final ran = await asAgent('project.test', {'id': 'p1'});
      expect(ran['ok'], isTrue, reason: jsonEncode(ran));
      expect(ran['recorded'], isFalse);
      expect(
        ((await asAgent('project.new', {'board': 'uno'}))['error']
            as Map)['type'],
        'needs_user',
      );
      await call('agent.access.set', {'access': 'setup'});
      final made = await asAgent('project.new', {'board': 'uno'});
      expect(made['ok'], isTrue, reason: jsonEncode(made));
      expect((made['project'] as Map)['trusted'], isFalse);
      expect(
        (await asAgent('parts.set', {'kind': 'led', 'count': 1}))['ok'],
        isTrue,
      );
      for (final (command, args) in [
        ('project.remove', {'id': 'p1'}),
        ('project.trust', {'id': 'p2'}),
        ('project.flash', {'id': 'p1', 'port': 'usb:2341:0043'}),
        ('project.export', {'id': 'p1'}),
        ('project.import', {'data': ''}),
        ('project.test', {'id': 'p1', 'port': 'usb:2341:0043'}),
        (
          'project.photo.add',
          {'id': 'p1', 'entry': 'l1', 'path': '/etc/hosts'},
        ),
        ('parts.remove', {'kind': 'led'}),
        ('project.photo', {'id': 'p1', 'photo': 'ph1'}),
      ]) {
        final r = await asAgent(command, args);
        expect((r['error'] as Map?)?['type'], 'needs_user', reason: command);
      }
    });
  });
}
