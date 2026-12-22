import 'dart:io';

import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

/// The radio parts one at a time: what each one does on its own, and that
/// FORMAT.md describes each.
void main() {
  test(
    'FORMAT.md has a section for every radio part kind and the level shifter',
    () {
      final text = File('FORMAT.md').readAsStringSync();
      for (final k in [...radioKinds, levelShifterKind]) {
        expect(text, contains('### ${k.id}\n'), reason: k.id);
        expect(partKindById[k.id], same(k));
      }
    },
  );

  test('CRC_A matches ISO 14443-3: HLTA is 50 00 57 CD', () {
    expect(crcA([0x50, 0x00]), [0x57, 0xCD]);
  });

  test('the IR receiver lags the light by the same 100 us at each edge, '
      'so a remote frame keeps its marks', () async {
    final sim = Simulation.load('''
format: 1
board: esp32
parts:
  - {id: rx, kind: ir_receiver}
  - {id: remote, kind: ir_remote}
nets:
  - [board.IO27, rx.out]
  - [board.3V3, rx.vcc]
  - [board.GND, rx.gnd]
''');
    final pin = sim.wiring.pins[27]!;
    final edges = <(int, bool?)>[];
    pin.net.listen((n) => edges.add((sim.timeNs ~/ 1000, n.level)));
    sim.runFor(const Duration(milliseconds: 5));
    final start = sim.timeNs ~/ 1000;
    sim.part<IrRemoteModel>('remote').send(0x45);
    sim.runFor(const Duration(milliseconds: 100));
    expect(edges.first, (start + 100, false));
    final times = [
      for (var i = 1; i < edges.length; i++) edges[i].$1 - edges[i - 1].$1,
    ];
    final f = IrDecode.frame(times)!;
    expect(f.fields, (0x00, 0x45));
    expect(times.first, IrTiming.necHeaderMark);
    expect(sim.partState('rx')['last_code'], 'NEC address 0x0 command 0x45');
    await sim.dispose();
  });

  test('an unpowered IR receiver hears nothing', () async {
    final sim = Simulation.load('''
format: 1
board: esp32
parts:
  - {id: rx, kind: ir_receiver}
  - {id: remote, kind: ir_remote}
nets:
  - [board.IO27, rx.out]
''');
    sim.part<IrRemoteModel>('remote').send(0x45);
    sim.runFor(const Duration(milliseconds: 100));
    expect(sim.partState('rx')['codes'], 0);
    await sim.dispose();
  });

  test('a held remote key repeats every 110 ms until it is let go', () async {
    final sim = Simulation.load('''
format: 1
board: esp32
parts:
  - {id: rx, kind: ir_receiver}
  - {id: remote, kind: ir_remote}
nets:
  - [board.3V3, rx.vcc]
  - [board.GND, rx.gnd]
''');
    sim.control('remote', 'play', true);
    sim.runFor(const Duration(milliseconds: 500));
    sim.control('remote', 'play', false);
    final held = sim.partState('remote')['sent'] as int;
    expect(held, inInclusiveRange(4, 5));
    sim.runFor(const Duration(milliseconds: 500));
    expect(sim.partState('remote')['sent'], held);
    expect(sim.partState('rx')['codes'], held);
    await sim.dispose();
  });

  test('the remote socket switches on its own codes only, and its handset '
      'reaches a receiver', () async {
    final sim = Simulation.load('''
format: 1
board: esp32
parts:
  - {id: socket, kind: rf433_socket, props: {on_code: 1234, off_code: 4321}}
  - {id: other, kind: rf433_socket, props: {on_code: 999, off_code: 998}}
  - {id: rx, kind: rf433_receiver}
nets:
  - [board.3V3, rx.vcc]
  - [board.GND, rx.gnd]
''');
    sim.control('socket', 'press_on', true);
    sim.runFor(const Duration(milliseconds: 600));
    expect(sim.partState('socket')['on'], isTrue);
    expect(sim.partState('other')['on'], isFalse);
    expect(sim.partState('rx')['last_code'], 1234);
    expect(sim.partState('rx')['last_protocol'], 1);
    sim.control('socket', 'press_off', true);
    sim.runFor(const Duration(milliseconds: 600));
    expect(sim.partState('socket')['on'], isFalse);
    expect(sim.partState('socket')['switches'], 2);
    await sim.dispose();
  });

  test('a card on the reader answers REQA, select, and value blocks with '
      'INCREMENT and TRANSFER after authentication', () async {
    final sim = Simulation.load('''
format: 1
board: esp32
parts:
  - {id: card, kind: rfid_card, props: {uid: 01 02 03 04}}
''');
    final card = sim.part<RfidCardModel>('card');
    List<int> crc(List<int> b) => [...b, ...crcA(b)];
    expect(card.exchange([0x26], 7), isNull, reason: 'not on the reader');
    sim.control('card', 'tapped', true);
    expect(card.exchange([0x26], 7)!.$1, [0x04, 0x00]);
    expect(card.exchange([0x93, 0x20], 0)!.$1, [1, 2, 3, 4, 4]);
    final sak = card.exchange(crc([0x93, 0x70, 1, 2, 3, 4, 4]), 0)!;
    expect(sak.$1.first, 0x08);
    // Reading before authenticating is refused.
    expect(card.exchange(crc([0x30, 5]), 0)!.$2, 4);
    expect(
      card.authenticate(true, 5, RfidCardModel.transportKey, [1, 2, 3, 4]),
      isTrue,
    );
    // Make block 5 a value block holding 10, then add 5 and store it.
    expect(card.exchange(crc([0xA0, 5]), 0)!.$1, [0x0A]);
    final value = [
      10,
      0,
      0,
      0,
      0xF5,
      0xFF,
      0xFF,
      0xFF,
      10,
      0,
      0,
      0,
      5,
      0xFA,
      5,
      0xFA,
    ];
    expect(card.exchange(crc(value), 0)!.$1, [0x0A]);
    expect(card.exchange(crc([0xC1, 5]), 0)!.$1, [0x0A]);
    expect(card.exchange(crc([5, 0, 0, 0]), 0), isNull);
    expect(card.exchange(crc([0xB0, 5]), 0)!.$1, [0x0A]);
    expect(card.blocks[5].sublist(0, 4), [15, 0, 0, 0]);
    // A trailer reads back with key A as zeros.
    expect(card.exchange(crc([0x30, 7]), 0)!.$1.sublist(0, 7), [
      0,
      0,
      0,
      0,
      0,
      0,
      0xFF,
    ]);
    // A wrong key sends the card back to idle.
    expect(
      card.authenticate(true, 5, [0, 0, 0, 0, 0, 0], [1, 2, 3, 4]),
      isFalse,
    );
    expect(card.exchange(crc([0x30, 5]), 0), isNull);
    // Halted, only WUPA wakes it.
    expect(card.exchange([0x26], 7), isNotNull);
    card.exchange([0x93, 0x20], 0);
    card.exchange(crc([0x93, 0x70, 1, 2, 3, 4, 4]), 0);
    expect(card.exchange(crc([0x50, 0x00]), 0), isNull);
    expect(card.exchange([0x26], 7), isNull);
    expect(card.exchange([0x52], 7), isNotNull);
    await sim.dispose();
  });

  test('the LD2410 acknowledges its configuration commands and holds back '
      'data frames in configuration mode', () async {
    final sim = Simulation.load('''
format: 1
board: esp32
parts:
  - {id: radar, kind: ld2410}
nets:
  - [board.5V, radar.vcc]
  - [board.GND, radar.gnd]
''');
    final radar = sim.part<Ld2410Model>('radar');
    sim.runFor(const Duration(milliseconds: 350));
    final before = radar.frames;
    expect(before, 3);
    final enter = radar.answer([0xFF, 0x00, 0x01, 0x00])!;
    expect(enter.sublist(4, 10), [0x08, 0x00, 0xFF, 0x01, 0x00, 0x00]);
    sim.runFor(const Duration(milliseconds: 300));
    expect(radar.frames, before);
    final fw = radar.answer([0xA0, 0x00])!;
    expect(fw.sublist(12, 14), [0x02, 0x01]);
    final cfg = radar.answer([0x61, 0x00])!;
    expect(cfg[4], 28);
    radar.answer([0x62, 0x00]);
    radar.answer([0xFE, 0x00]);
    sim.control('radar', 'person', true);
    sim.runFor(const Duration(milliseconds: 150));
    expect(radar.frames, greaterThan(before));
    final frame = radar.dataFrame();
    expect(frame[4], 35, reason: 'an engineering frame');
    expect(frame[8], 3, reason: 'a moving and a still target');
    // A command outside configuration mode fails.
    expect(radar.answer([0xA0, 0x00])![8], 0x01);
    await sim.dispose();
  });
}
