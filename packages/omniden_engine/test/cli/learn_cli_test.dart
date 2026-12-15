@TestOn('mac-os || linux')
@Timeout(Duration(seconds: 90))
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart' show UsageException;
import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';

/// `omni learn`, the way a learner drives it from the command line.
void main() {
  late Directory home;
  final secrets = InMemorySecretStore();

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_learn_cli');
  });

  tearDown(() async {
    await home.delete(recursive: true);
  });

  Future<(int, String)> omni(List<String> args, {String input = ''}) async {
    final out = StringBuffer();
    final code = await OmniCommandRunner(
      out: out,
      input: Stream.value(utf8.encode(input)),
      engineFactory: (h, {tap}) => OmniEngine.open(
        home: h,
        secrets: secrets,
        tap: tap,
        mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
      ),
    ).run(['--home', home.path, 'learn', ...args]);
    return (code, out.toString());
  }

  Map<String, Object?> json(String out) =>
      jsonDecode(out.substring(out.indexOf('{'))) as Map<String, Object?>;

  test('every verb sends its learn command', () {
    final verbs = OmniCommandRunner(out: StringBuffer()).verbCommands;
    for (final v in [
      'list',
      'show',
      'wiring',
      'flash',
      'verify',
      'done',
      'sketch',
      'next',
      'export',
      'import',
      'doctor',
    ]) {
      expect(verbs['learn $v'], contains('learn.$v'), reason: v);
    }
  });

  test('list, next and show', () async {
    final (code, out) = await omni(['list', '--track', 'foundations']);
    expect(code, 0);
    final tracks = json(out)['tracks'] as List;
    expect((tracks.single as Map)['of'], 9);
    expect(json((await omni(['next'])).$2)['next'], 'foundations-01');

    final (shown, md) = await omni(['show', 'uno-06', '--markdown']);
    expect(shown, 0);
    expect(md, startsWith('# A button turns the LED on'));
    expect(md, contains('## Learn'));
    expect(md, contains('```cpp\n// Lesson 06'));
    expect(md, contains('1. **Light it while the button is up:**'));
    expect(md, contains('   1. LOW'));
    final (missing, _) = await omni(['show', 'uno-99']);
    expect(missing, 1);
  });

  test('wiring lists the connections', () async {
    final (code, out) = await omni(['wiring', 'uno-06', '--exercise', '3']);
    expect(code, 0);
    expect(json(out)['connections'], contains('pin D3 -> btn2 (Button 2) a'));
  });

  test('verify runs the check in the simulator', () async {
    final (code, out) = await omni(['verify', 'uno-06']);
    expect(code, 0, reason: out);
    expect((json(out)['result'] as Map)['passed'], isTrue);
    final (exercise, eOut) = await omni(['verify', 'uno-06', '-e', '2']);
    expect(exercise, 0, reason: eOut);
    // The lesson's own program against an exercise that asks for a change.
    final lessonHex = '${home.path}/lesson.hex';
    File(lessonHex).writeAsStringSync(
      File('../../lessons/uno/06-button-led/sketch/sketch.hex')
          .readAsStringSync(),
    );
    final (wrong, wOut) = await omni([
      'verify',
      'uno-06',
      '-e',
      '1',
      '--hex',
      lessonHex,
    ]);
    expect(wrong, 1);
    expect((json(wOut)['result'] as Map)['passed'], isFalse);
  });

  test('verify on the board asks for the reading and what was seen', () async {
    final (code, out) = await omni([
      'verify',
      'foundations-01',
      '--board',
    ], input: 'a lot\n9.3\n');
    expect(code, 0, reason: out);
    expect(out, contains('Read the current'));
    expect(out, contains('Your reading: Your reading: '));
    expect((json(out)['result'] as Map)['where'], 'board');

    final (seen, sOut) = await omni([
      'verify',
      'uno-06',
      '--board',
    ], input: 'maybe\nn\n');
    expect(seen, 1);
    expect(sOut, contains('At about 0.5 s: press btn.'));
    expect(sOut, contains('Did you see it? (y/n) Did you see it? (y/n) '));
    expect((json(sOut)['result'] as Map)['passed'], isFalse);

    final (given, _) = await omni(['verify', 'uno-14', '--board', '--seen']);
    expect(given, 0);
  });

  test('done takes the quiz answers', () async {
    final (code, out) = await omni(['done', 'uno-06', '--quiz', '1,1,0']);
    expect(code, 0);
    expect(json(out)['quiz'], containsPair('right', 3));
    expect(
      () => omni(['done', 'uno-06', '--quiz', 'b,c']),
      throwsA(isA<UsageException>()),
    );
    final listed = json((await omni(['list', '--track', 'uno'])).$2);
    final lessons =
        ((listed['tracks'] as List).single as Map)['lessons'] as List;
    expect(
      lessons.cast<Map>().firstWhere((l) => l['id'] == 'uno-06')['state'],
      'done',
    );
  });

  test('export and import', () async {
    final folder = Directory('${home.path}/sketches')..createSync();
    final (code, out) = await omni(['export', 'uno-02', '--to', folder.path]);
    expect(code, 0, reason: out);
    expect(
      File('${folder.path}/02_blink_fade_pin9/02_blink_fade_pin9.ino')
          .existsSync(),
      isTrue,
    );
    final (again, _) = await omni(['export', 'uno-02', '--to', folder.path]);
    expect(again, 1);
    final (dry, dOut) = await omni(['import', folder.path, '--dry-run']);
    expect(dry, 0);
    expect(
      (json(dOut)['imported'] as List).single,
      containsPair('lesson', 'uno-02'),
    );
    final (imported, _) = await omni(['import', folder.path]);
    expect(imported, 0);
    final shown = json((await omni(['show', 'uno-02'])).$2);
    expect((shown['progress'] as Map)['how'], 'import');
  });

  test('flash needs a port, and doctor reports', () async {
    expect(() => omni(['flash', 'uno-06']), throwsA(isA<UsageException>()));
    final (code, out) = await omni(['doctor']);
    expect(code, 0, reason: out);
    expect(json(out)['ok'], isTrue);
  });
}
