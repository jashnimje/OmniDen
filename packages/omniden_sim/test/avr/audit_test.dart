// Tests for the CPU bugs found reading the vendored core. Each one failed
// before its fix.
import 'dart:typed_data';

import 'package:omniden_sim/src/avr/cpu/cpu.dart';
import 'package:omniden_sim/src/avr/cpu/instruction.dart';
import 'package:omniden_sim/src/avr/utils/assembler.dart';
import 'package:test/test.dart';

const sreg = 95;
const c = 0x01, z = 0x02, n = 0x04, v = 0x08, s = 0x10, h = 0x20;

void main() {
  late CPU cpu;

  setUp(() => cpu = CPU(Uint16List(0x8000)));

  void load(List<String> lines) {
    final res = assemble(lines.join('\n'));
    expect(res.errors, isEmpty);
    cpu.progBytes.setAll(0, res.bytes);
  }

  test('NOP leaves SREG alone', () {
    load(['NOP']);
    cpu.data[sreg] = z | n | v;
    avrInstruction(cpu);
    expect(cpu.data[sreg], z | n | v);
  });

  test('SLEEP calls the sleep hook and writes no memory', () {
    load(['SLEEP', 'NOP']);
    cpu.data[24] = 0x5a;
    final before = Uint8List.fromList(cpu.data);
    var slept = 0;
    cpu.onSleep = () => slept++;
    avrInstruction(cpu);
    expect(slept, 1);
    expect(cpu.pc, 1);
    expect(cpu.data, before);
  });

  test('DEC sets V only when the value was 0x80', () {
    load(['DEC r16', 'DEC r16']);
    cpu.data[16] = 0x05;
    avrInstruction(cpu);
    expect(cpu.data[16], 4);
    expect(cpu.data[sreg] & (v | s), 0);
    cpu.data[16] = 0x80;
    avrInstruction(cpu);
    expect(cpu.data[16], 0x7f);
    expect(cpu.data[sreg] & (v | s), v | s);
  });

  test('NEG of 0x80 sets V', () {
    load(['NEG r16']);
    cpu.data[16] = 0x80;
    avrInstruction(cpu);
    expect(cpu.data[16], 0x80);
    expect(cpu.data[sreg] & v, v);
    expect(cpu.data[sreg] & c, c);
  });

  test('ADD sets H from the carry out of bit 3', () {
    load(['ADD r16, r17', 'ADD r16, r17']);
    cpu.data[16] = 0x08;
    cpu.data[17] = 0x08;
    avrInstruction(cpu);
    expect(cpu.data[sreg] & h, h);
    cpu.data[16] = 0x01;
    cpu.data[17] = 0x01;
    avrInstruction(cpu);
    expect(cpu.data[sreg] & h, 0);
  });

  test('SBC tests the low 8 bits of its result for zero', () {
    // 0 - 255 - 1 is -256, which is 0 in 8 bits, so Z stays set.
    load(['SBC r16, r17']);
    cpu.data[16] = 0;
    cpu.data[17] = 255;
    cpu.data[sreg] = z | c;
    avrInstruction(cpu);
    expect(cpu.data[16], 0);
    expect(cpu.data[sreg] & z, z);
  });

  test('SBIW keeps H, which it does not affect', () {
    load(['SBIW r24, 1']);
    cpu.data[sreg] = h;
    cpu.data[24] = 0x11;
    avrInstruction(cpu);
    expect(cpu.data[24], 0x10);
    expect(cpu.data[sreg] & h, h);
  });
}
