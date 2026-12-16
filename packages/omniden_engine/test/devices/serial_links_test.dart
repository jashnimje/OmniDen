import 'dart:async';
import 'dart:convert';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

/// A board on a phone's USB port: answers describe and pin.write lines.
class _FakeLink implements SerialLink {
  final _in = StreamController<List<int>>();
  final written = <Map<String, Object?>>[];
  var baud = 0;
  var closed = false;
  ({bool? dtr, bool? rts})? lines;

  @override
  Stream<List<int>> get input => _in.stream;

  @override
  Future<void> write(List<int> bytes) async {
    for (final line in utf8.decode(bytes).split('\n')) {
      if (line.trim().isEmpty) continue;
      final json = jsonDecode(line) as Map<String, Object?>;
      written.add(json);
      final reply = switch (json['cmd']) {
        'describe' => {'event': 'describe', 'board': 'esp32', 'node': 'desk'},
        _ => {'event': 'ok'},
      };
      _in.add(utf8.encode('${jsonEncode({...reply, 'id': json['id']})}\n'));
    }
  }

  @override
  Future<void> setLines({bool? dtr, bool? rts}) async =>
      lines = (dtr: dtr, rts: rts);

  @override
  Future<void> setBaud(int baud) async => this.baud = baud;

  @override
  Future<void> close() async {
    closed = true;
    await _in.close();
  }
}

/// A port whose adapter takes half of each write, then the rest a moment
/// later, as a full USB buffer does. It answers each complete line.
class _ChunkedLink extends _FakeLink {
  final wire = <int>[];
  final _line = <int>[];

  @override
  Future<void> write(List<int> bytes) async {
    final half = bytes.length ~/ 2;
    _take(bytes.sublist(0, half));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    _take(bytes.sublist(half));
  }

  void _take(List<int> part) {
    wire.addAll(part);
    for (final b in part) {
      if (b != 0x0A) {
        _line.add(b);
        continue;
      }
      final text = utf8.decode(_line, allowMalformed: true);
      _line.clear();
      // A garbled line gets no answer, as on a real board.
      final json = text.startsWith('{') && text.endsWith('}')
          ? (() {
              try {
                return jsonDecode(text);
              } on FormatException {
                return null;
              }
            })()
          : null;
      if (json is Map) {
        _in.add(
          utf8.encode('${jsonEncode({'event': 'ok', 'id': json['id']})}\n'),
        );
      }
    }
  }
}

class _FakeLinks implements SerialLinks {
  var link = _FakeLink();
  _FakeLink? next;
  final opened = <(String, int)>[];

  @override
  Future<List<String>> ports() async => ['usb:/dev/bus/usb/001/002'];

  @override
  Future<SerialLink> open(String path, int baud) async {
    opened.add((path, baud));
    return link = next ?? _FakeLink();
  }
}

void main() {
  test('a board on a platform USB port is found and driven', () async {
    final links = _FakeLinks();
    final channel = SerialChannel(links: links);
    addTearDown(channel.close);
    final manifest = DriverRegistry.withBuiltIns()['omniden_board']!;
    final found = await channel.discover(manifest, ports: () => links.ports());
    expect(found.single['host'], 'usb:/dev/bus/usb/001/002');
    expect(found.single['stableId'], 'desk');
    expect(links.opened.single.$2, 115200);

    final reply = await channel.send(
      ChannelRequest(
        device: const Device(
          id: 'desk',
          name: 'Desk',
          driverId: 'omniden_board',
          host: 'usb:/dev/bus/usb/001/002',
        ),
        manifest: manifest,
        command: const {'cmd': 'pin.write', 'pin': 4, 'value': 1},
        context: const TemplateContext(),
      ),
    );
    expect(reply.json?['event'], 'ok');
    expect(links.link.written.last, containsPair('cmd', 'pin.write'));
  });

  test('two devices on one port never interleave their lines, even when '
      'the adapter takes each write in two parts', () async {
    final link = _ChunkedLink();
    final links = _FakeLinks()..next = link;
    final channel = SerialChannel(links: links);
    addTearDown(channel.close);
    final manifest = DriverRegistry.withBuiltIns()['omniden_board']!;
    ChannelRequest to(String id, int pin) => ChannelRequest(
      device: Device(
        id: id,
        name: id,
        driverId: 'omniden_board',
        host: 'usb:/dev/bus/usb/001/002',
      ),
      manifest: manifest,
      command: {'cmd': 'pin.write', 'pin': pin, 'value': 1},
      context: const TemplateContext(),
    );
    final replies = await Future.wait([
      channel.send(to('desk', 4)),
      channel.send(to('hall', 5)),
    ]);
    expect(links.opened, hasLength(1), reason: 'one reader per port');
    expect(replies.map((r) => r.json?['event']), ['ok', 'ok']);
    final lines = utf8.decode(link.wire).trim().split('\n');
    expect(lines, hasLength(2));
    expect(lines.map((l) => (jsonDecode(l) as Map)['pin']), [4, 5]);
  });

  test('a usb: port counts as a serial host', () {
    expect(isSerialHost('usb:/dev/bus/usb/001/002'), isTrue);
    expect(isLinkPort('usb:/dev/bus/usb/001/002'), isTrue);
    expect(isLinkPort('/dev/cu.usbmodem1101'), isFalse);
  });
}
