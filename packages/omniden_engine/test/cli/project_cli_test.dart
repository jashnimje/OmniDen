@TestOn('mac-os || linux')
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart' show UsageException;
import 'package:image/image.dart' as img;
import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// `omni project` and `omni parts`, the way a maker drives them from the
/// command line: every verb, each against the engine's own command.
void main() {
  late Directory home;
  late Directory work;
  final secrets = InMemorySecretStore();

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_project_cli');
    work = await Directory.systemTemp.createTemp('omni_project_work');
  });

  tearDown(() async {
    await home.delete(recursive: true);
    await work.delete(recursive: true);
  });

  Future<(int, String)> omni(List<String> args) async {
    final out = StringBuffer();
    final code = await OmniCommandRunner(
      out: out,
      engineFactory: (h, {tap}) => OmniEngine.open(
        home: h,
        secrets: secrets,
        tap: tap,
        mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      ),
    ).run(['--home', home.path, ...args]);
    return (code, out.toString());
  }

  Map<String, Object?> json(String out) =>
      jsonDecode(out.substring(out.indexOf('{'))) as Map<String, Object?>;

  Future<Map<String, Object?>> ok(List<String> args) async {
    final (code, out) = await omni(args);
    expect(code, 0, reason: '${args.join(' ')}: $out');
    return json(out);
  }

  test('every verb says the command it sends, with help', () {
    final runner = OmniCommandRunner(out: StringBuffer());
    final verbs = runner.verbCommands;
    const expected = {
      'project list': 'project.list',
      'project show': 'project.show',
      'project new': 'project.new',
      'project set': 'project.update',
      'project remove': 'project.remove',
      'project trust': 'project.trust',
      'project require add': 'project.require.add',
      'project require set': 'project.require.set',
      'project require remove': 'project.require.remove',
      'project test': 'project.test',
      'project part set': 'project.part.set',
      'project part remove': 'project.part.remove',
      'project parts': 'project.parts',
      'project order': 'project.order',
      'project bought': 'project.bought',
      'project code list': 'project.code',
      'project code save': 'project.code.save',
      'project code use': 'project.code.use',
      'project flash': 'project.flash',
      'project task add': 'project.task.add',
      'project task done': 'project.task.set',
      'project task set': 'project.task.set',
      'project task remove': 'project.task.remove',
      'project log add': 'project.log.add',
      'project log set': 'project.log.set',
      'project log remove': 'project.log.remove',
      'project photo add': 'project.photo.add',
      'project photo get': 'project.photo',
      'project photo remove': 'project.photo.remove',
      'project circuit save': 'project.circuit.save',
      'project circuit restore': 'project.circuit.restore',
      'project home plan': 'project.home',
      'project home link': 'project.home.link',
      'project home apply': 'project.home.apply',
      'project export': 'project.export',
      'project import': 'project.import',
      'parts list': 'parts.list',
      'parts kinds': 'parts.kinds',
      'parts set': 'parts.set',
      'parts remove': 'parts.remove',
    };
    for (final MapEntry(:key, :value) in expected.entries) {
      expect(verbs[key], {value}, reason: key);
    }
    expect(
      verbs.keys.where(
        (k) => k.startsWith('project ') || k.startsWith('parts '),
      ),
      unorderedEquals(expected.keys),
    );
    // Each has a line of help.
    for (final words in expected.keys) {
      var c = runner.commands[words.split(' ').first]!;
      for (final w in words.split(' ').skip(1)) {
        c = c.subcommands[w]!;
      }
      expect(c.description.length, greaterThan(20), reason: words);
    }
  });

  test('a project from the command line, end to end', () async {
    var p = await ok(['project', 'new', '--lesson', 'uno-02']);
    expect((p['project'] as Map)['id'], 'p1');
    await ok(['project', 'set', 'p1', '--goal', 'Blink by the door']);
    await ok([
      'project',
      'require',
      'add',
      'p1',
      'It says hi',
      '--check',
      '{"kind":"serial","lines":["hi"]}',
    ]);
    await ok(['project', 'require', 'set', 'p1', 'r2', '--text', 'It says hi']);
    final sketch = File('${work.path}/hi.ino')
      ..writeAsStringSync(
        'void setup() { Serial.begin(9600); Serial.println("hi"); }\n'
        'void loop() {}\n',
      );
    await ok(['project', 'code', 'save', 'p1', '--file', sketch.path]);
    final tested = await ok(['project', 'test', 'p1', '--req', 'r2']);
    expect(tested['passed'], 1);
    final (_, source) = await omni([
      'project',
      'code',
      'list',
      'p1',
      '--version',
      '2',
      '--source',
    ]);
    expect(source, contains('println("hi")'));
    await ok(['project', 'code', 'use', 'p1', '1']);
    await ok(['project', 'require', 'remove', 'p1', 'r2']);

    await ok(['project', 'part', 'set', 'p1', 'button', '--count', '2']);
    await ok([
      'project',
      'part',
      'set',
      'p1',
      '--name',
      'Box',
      '--price',
      '3',
      '--supplier',
      'Shop',
    ]);
    final parts = await ok(['project', 'parts', 'p1']);
    expect(
      (parts['parts'] as List).map((r) => (r as Map)['kind']),
      contains('item:box'),
    );
    final (_, csv) = await omni(['project', 'order', 'p1', '--csv']);
    expect(csv, startsWith('Supplier,Part number,Quantity,Description'));
    await ok(['project', 'bought', 'p1', '--kinds', 'button']);
    await ok(['project', 'part', 'remove', 'p1', 'button']);

    final task = await ok(['project', 'task', 'add', 'p1', 'Buy a box']);
    final t = task['task'] as String;
    await ok(['project', 'task', 'done', 'p1', t]);
    await ok(['project', 'task', 'done', 'p1', t, '--undo']);
    await ok(['project', 'task', 'set', 'p1', t, '--stage', 'final']);
    await ok(['project', 'task', 'remove', 'p1', t]);

    final entry =
        (await ok(['project', 'log', 'add', 'p1', 'Wired']))['entry'] as String;
    await ok(['project', 'log', 'set', 'p1', entry, 'Wired it all']);
    final photo = File('${work.path}/bench.jpg')
      ..writeAsBytesSync(img.encodeJpg(img.Image(width: 8, height: 6)));
    final ph =
        (await ok([
              'project',
              'photo',
              'add',
              'p1',
              entry,
              photo.path,
            ]))['photo']
            as String;
    final (_, wrote) = await omni([
      'project',
      'photo',
      'get',
      'p1',
      ph,
      '--out',
      '${work.path}/copy.jpg',
    ]);
    expect(wrote.trim(), 'Wrote ${work.path}/copy.jpg');
    expect(
      File('${work.path}/copy.jpg').readAsBytesSync(),
      photo.readAsBytesSync(),
    );
    await ok(['project', 'photo', 'remove', 'p1', ph]);
    await ok(['project', 'log', 'remove', 'p1', entry]);

    await ok(['project', 'circuit', 'save', 'p1', 'First wiring']);
    await ok(['project', 'circuit', 'restore', 'p1', '1']);
    final plan = await ok(['project', 'home', 'plan', 'p1']);
    expect((plan['pins'] as List).single['pin'], 'D9');
    // No board in the home to link to or set up.
    expect((await omni(['project', 'home', 'link', 'p1', 'nope'])).$1, 1);
    expect((await omni(['project', 'home', 'apply', 'p1', 'nope'])).$1, 1);
    expect(
      (await omni(['project', 'flash', 'p1', '--port', '/dev/none'])).$1,
      1,
    );

    final out = await ok(['project', 'export', 'p1', '--to', work.path]);
    final file = out['file'] as String;
    expect(File(file).existsSync(), isTrue);
    p = await ok(['project', 'import', file]);
    expect((p['project'] as Map)['trusted'], isFalse);
    await ok(['project', 'trust', 'p2']);
    final list = await ok(['project', 'list']);
    expect((list['projects'] as List).length, 2);
    await ok(['project', 'show', 'p2']);
    await ok(['project', 'remove', 'p2']);
  });

  test('a project that joins the home offers its behaviour as automations '
      'from the command line', () async {
    final manifest = File('${work.path}/light.json')
      ..writeAsStringSync(
        jsonEncode({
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
        }),
      );
    // The light is set up on the engine itself, as the app would add it.
    Future<Map<String, Object?>> engine(
      String command,
      Map<String, Object?> args,
    ) async {
      final e = await OmniEngine.open(
        home: home,
        secrets: secrets,
        mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      );
      try {
        return await e.handle(command, args);
      } finally {
        await e.close();
      }
    }

    expect(
      (await engine('driver.register', {
        'manifest': jsonDecode(manifest.readAsStringSync()),
      }))['ok'],
      isTrue,
    );
    expect(
      (await engine('device.add', {
        'id': 'lamp',
        'name': 'Lamp',
        'driver': 'test_light',
      }))['ok'],
      isTrue,
    );
    await ok(['project', 'new', '--board', 'uno', '--name', 'Evening']);
    await ok(['project', 'require', 'add', 'p1', 'at 7 pm turn on Lamp']);
    await ok(['project', 'home', 'link', 'p1', 'lamp']);
    final plan = await ok(['project', 'home', 'plan', 'p1']);
    final offered = (plan['suggestions'] as List).single as Map;
    expect(offered['words'], 'From Evening: at 7 pm turn on Lamp');
    expect(jsonEncode(offered['spec']), contains('lamp.power'));
  });

  test('My parts from the command line', () async {
    await ok(['parts', 'set', 'led', '--count', '10', '--price', '0.05']);
    await ok(['parts', 'set', 'led', '--add', '-2']);
    await ok(['parts', 'set', '--name', 'Hook-up wire', '--supplier', 'Shop']);
    final list = await ok(['parts', 'list']);
    expect(
      (list['parts'] as List).map((p) => [(p as Map)['kind'], p['count']]),
      [
        ['item:hook_up_wire', 0],
        ['led', 8],
      ],
    );
    expect(((await ok(['parts', 'kinds']))['kinds'] as List), isNotEmpty);
    await ok(['parts', 'remove', 'led']);
  });

  test('a HEIC photo is stopped with how to convert it first', () async {
    await ok(['project', 'new', '--board', 'uno']);
    final heic = File('${work.path}/IMG_0001.HEIC')
      ..writeAsBytesSync(File('test/fixtures/small.heic').readAsBytesSync());
    expect(
      () => omni(['project', 'photo', 'add', 'p1', 'l1', heic.path]),
      throwsA(
        isA<UsageException>().having(
          (e) => e.message,
          'message',
          allOf(contains('HEIC'), contains('Convert it first')),
        ),
      ),
    );
    // The engine refuses one sent around the CLI, as a backstop.
    final e = await OmniEngine.open(
      home: home,
      secrets: secrets,
      mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    );
    try {
      final r = await e.handle('project.photo.add', {
        'id': 'p1',
        'entry': 'l1',
        'data': base64Encode(heic.readAsBytesSync()),
      });
      expect((r['error'] as Map)['message'], contains('HEIC'));
    } finally {
      await e.close();
    }
  });

  test('a verb missing its words says what it needs', () async {
    expect(() => omni(['project', 'show']), throwsA(isA<UsageException>()));
    expect(() => omni(['parts', 'set']), throwsA(isA<UsageException>()));
    expect(
      () => omni(['project', 'require', 'add', 'p1', 'x', '--check', 'nope']),
      throwsA(isA<UsageException>()),
    );
  });
}
