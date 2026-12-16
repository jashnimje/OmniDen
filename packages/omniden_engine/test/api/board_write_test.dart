import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/flash_commands.dart';
import 'package:omniden_engine/src/api/hub_phone_session.dart';
import 'package:omniden_engine/src/devices/flash/esp_rom.dart';
import 'package:test/test.dart';

import '../devices/fake_mdns.dart';
import '../devices/flash/fake_rom.dart';

class _Links implements SerialLinks {
  _Links(this.rom);

  final FakeRom rom;

  @override
  Future<List<String>> ports() async => ['usb:/dev/bus/usb/001/005'];

  @override
  Future<SerialLink> open(String path, int baud) async => rom;
}

/// `board.write`: firmware sent as bytes, for a phone that flashes a board
/// plugged into the hub. The engine opens no file for it.
void main() {
  late Directory home;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('omni_write');
  });

  tearDown(() => home.delete(recursive: true));

  Future<OmniEngine> open({SerialLinks? links}) => OmniEngine.open(
    home: Directory('${home.path}/engine'),
    secrets: InMemorySecretStore(),
    mdns: MdnsDiscovery(client: () => FakeMdns(const [])),
    serialLinks: links,
  );

  String b64(int length, int fill) =>
      base64Encode(Uint8List(length)..fillRange(0, length, fill));

  test('writes images sent as base64 at their addresses', () async {
    final rom = FakeRom.listen(EspChip.esp32)..start();
    final engine = await open(links: _Links(rom));
    addTearDown(engine.close);
    final r = await engine.handle('board.write', {
      'port': 'usb:/dev/bus/usb/001/005',
      'chip': 'esp32',
      'images': [
        {'data': b64(5000, 4), 'offset': '0x10000', 'name': 'app.bin'},
        {'data': b64(2000, 3), 'offset': 0},
      ],
    });
    expect(r['ok'], isTrue, reason: '$r');
    expect(r['bytes'], 7000);
    expect(rom.read(0x10000, 5000), everyElement(4));
    expect(rom.read(0, 2000), everyElement(3));
  });

  test('refuses a file path, bad base64 and too many bytes', () async {
    final engine = await open();
    addTearDown(engine.close);
    Future<Map<String, Object?>> error(Map<String, Object?> args) async =>
        ((await engine.handle('board.write', args))['error'] as Map)
            .cast<String, Object?>();
    final file = await error({'port': 'usb:x', 'file': '/etc/hosts'});
    expect(file['type'], 'invalid');
    expect('${file['message']}', contains('not a file'));
    final listedFile = await error({
      'port': 'usb:x',
      'images': [
        {'file': '/etc/hosts', 'offset': 0},
      ],
    });
    expect(listedFile['type'], 'invalid');
    expect(
      (await error({
        'port': 'usb:x',
        'images': [
          {'data': '***', 'offset': 0},
        ],
      }))['message'],
      contains('base64'),
    );
    final big = await error({
      'port': 'usb:x',
      'images': [
        {'data': b64(FlashCommands.maxSentBytes + 1, 1), 'offset': 0},
      ],
    });
    expect('${big['message']}', contains('MB'));
    expect((await error({'port': 'usb:x'}))['type'], 'invalid');
  });

  test('an Uno takes the .hex text as its one image', () async {
    final engine = await open();
    addTearDown(engine.close);
    final r = await engine.handle('board.write', {
      'port': 'usb:x',
      'chip': 'uno',
      'images': [
        {'data': base64Encode(utf8.encode('not hex')), 'offset': 0},
      ],
    });
    expect((r['error'] as Map)['type'], 'invalid');
    final two = await engine.handle('board.write', {
      'port': 'usb:x',
      'chip': 'uno',
      'images': [
        {'data': b64(10, 1)},
        {'data': b64(10, 1)},
      ],
    });
    expect('${(two['error'] as Map)['message']}', contains('one .hex'));
  });

  test('an agent may not send it, at any access level', () {
    for (final access in AgentAccess.values) {
      expect(
        agentRefusal('board.write', const {}, access),
        isNotNull,
        reason: '$access',
      );
    }
  });

  test('a phone on the hub may send it, and the serial terminal, for a USB '
      'serial port only', () async {
    for (final command in [
      'board.write',
      'serial.open',
      'serial.write',
      'serial.set',
      'serial.close',
    ]) {
      expect(phoneCommandRefusal(command), isNull, reason: command);
    }
    expect(phoneCommandRefusal('board.flash'), isNotNull);
    final gate = PhoneGate(
      const PhoneSession('pixel', person: 'alex'),
      (command, args) async => {'ok': true},
    );
    final usb = await gate.admit('board.write', {
      'port': '/dev/cu.usbserial-1',
      'images': const [],
    });
    expect(usb.refusal, isNull);
    for (final command in ['board.write', 'serial.open']) {
      final file = await gate.admit(command, {'port': '/Users/me/.ssh/id'});
      expect(file.refusal, contains('not a USB serial port'), reason: command);
    }
  });
}
