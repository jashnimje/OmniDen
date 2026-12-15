// ignore_for_file: constant_identifier_names
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:omniden_sim/src/avr/cpu/cpu.dart';
import 'package:omniden_sim/src/avr/peripherals/eeprom.dart';

import 'test_utils.dart';

// EEPROM Registers
const EECR = 0x3f;
const EEDR = 0x40;
const EEARL = 0x41;
const EEARH = 0x42;
const SREG = 95;

// Register bit names
const EERE = 1;
const EEPE = 2;
const EEMPE = 4;
const EERIE = 8;
const EEPM0 = 16;
const EEPM1 = 32;

void main() {
  group('EEPROM', () {
    group('Reading the EEPROM', () {
      test('should return 0xff when reading from an empty location', () {
        final cpu = CPU(Uint16List(0x1000));
        AVREEPROM(cpu, EEPROMMemoryBackend(1024));
        cpu.writeData(EEARL, 0);
        cpu.writeData(EEARH, 0);
        cpu.writeData(EECR, EERE);
        cpu.tick();
        expect(cpu.cycles, equals(4));
        expect(cpu.data[EEDR], equals(0xff));
      });

      test('should return the value stored at the given EEPROM address', () {
        final cpu = CPU(Uint16List(0x1000));
        final eepromBackend = EEPROMMemoryBackend(1024);
        AVREEPROM(cpu, eepromBackend);
        eepromBackend.memory[0x250] = 0x42;
        cpu.writeData(EEARL, 0x50);
        cpu.writeData(EEARH, 0x2);
        cpu.writeData(EECR, EERE);
        cpu.tick();
        expect(cpu.data[EEDR], equals(0x42));
      });
    });

    group('Writing to the EEPROM', () {
      test('should write a byte to the given EEPROM address', () {
        final cpu = CPU(Uint16List(0x1000));
        final eepromBackend = EEPROMMemoryBackend(1024);
        AVREEPROM(cpu, eepromBackend);
        cpu.writeData(EEDR, 0x55);
        cpu.writeData(EEARL, 15);
        cpu.writeData(EEARH, 0);
        cpu.writeData(EECR, EEMPE);
        cpu.writeData(EECR, EEPE);
        cpu.tick();
        expect(cpu.cycles, equals(2));
        expect(eepromBackend.memory[15], equals(0x55));
        expect(cpu.data[EECR] & EEPE, equals(EEPE));
      });

      test('should not erase the memory when writing if EEPM1 is high', () {
        // We subtract 0x20 to translate from RAM address space to I/O register space
        final asm = asmProgram('''
          ; register addresses
          _REPLACE TWSR, ${EECR - 0x20}
          _REPLACE EEARL, ${EEARL - 0x20}
          _REPLACE EEDR, ${EEDR - 0x20}
          _REPLACE EECR, ${EECR - 0x20}

          LDI r16, 0x55
          OUT EEDR, r16
          LDI r16, 9
          OUT EEARL, r16
          SBI EECR, 5     ; EECR |= EEPM1
          SBI EECR, 2     ; EECR |= EEMPE
          SBI EECR, 1     ; EECR |= EEPE
        ''');

        final cpu = CPU(asm.program);
        final eepromBackend = EEPROMMemoryBackend(1024);
        AVREEPROM(cpu, eepromBackend);
        eepromBackend.memory[9] = 0x0f; // high four bits are cleared

        final runner = TestProgramRunner(cpu);
        runner.runInstructions(asm.instructionCount);

        // EEPROM was 0x0f, and our program wrote 0x55.
        // Since write (without erase) only clears bits, we expect 0x05 now.
        expect(eepromBackend.memory[9], equals(0x05));
      });

      test('should clear the EEPE bit and fire an interrupt when write has been completed', () {
        final cpu = CPU(Uint16List(0x1000));
        final eepromBackend = EEPROMMemoryBackend(1024);
        AVREEPROM(cpu, eepromBackend);
        cpu.writeData(EEDR, 0x55);
        cpu.writeData(EEARL, 15);
        cpu.writeData(EEARH, 0);
        cpu.writeData(EECR, EEMPE);
        cpu.data[SREG] = 0x80; // SREG: I-------
        cpu.writeData(EECR, EEPE | EERIE);
        cpu.cycles += 1000;
        cpu.tick();
        // At this point, write shouldn't be complete yet
        expect(cpu.data[EECR] & EEPE, equals(EEPE));
        expect(cpu.pc, equals(0));
        cpu.cycles += 10000000;
        // And now, 10 million cycles later, it should.
        cpu.tick();
        expect(eepromBackend.memory[15], equals(0x55));
        expect(cpu.data[EECR] & EEPE, equals(0));
        expect(cpu.pc, equals(0x2c)); // EEPROM Ready interrupt
      });

      test('should clear the fire an interrupt when there is a pending interrupt and the interrupt flag is enabled (issue #110)', () {
        final cpu = CPU(Uint16List(0x1000));
        final eepromBackend = EEPROMMemoryBackend(1024);
        AVREEPROM(cpu, eepromBackend);
        cpu.writeData(EEDR, 0x55);
        cpu.writeData(EEARL, 15);
        cpu.writeData(EEARH, 0);
        cpu.writeData(EECR, EEMPE);
        cpu.data[SREG] = 0x80; // SREG: I-------
        cpu.writeData(EECR, EEPE);
        cpu.cycles += 1000;
        cpu.tick();
        // At this point, write shouldn't be complete yet
        expect(cpu.data[EECR] & EEPE, equals(EEPE));
        expect(cpu.pc, equals(0));
        cpu.cycles += 10000000;
        // And now, 10 million cycles later, it should.
        cpu.tick();
        expect(eepromBackend.memory[15], equals(0x55));
        expect(cpu.data[EECR] & EEPE, equals(0));
        cpu.writeData(EECR, EERIE);
        cpu.tick();
        expect(cpu.pc, equals(0x2c)); // EEPROM Ready interrupt
      });

      test('should skip the write if EEMPE is clear', () {
        final cpu = CPU(Uint16List(0x1000));
        final eepromBackend = EEPROMMemoryBackend(1024);
        AVREEPROM(cpu, eepromBackend);
        cpu.writeData(EEDR, 0x55);
        cpu.writeData(EEARL, 15);
        cpu.writeData(EEARH, 0);
        cpu.writeData(EECR, EEMPE);
        cpu.cycles = 8; // waiting for more than 4 cycles should clear EEMPE
        cpu.tick();
        cpu.writeData(EECR, EEPE);
        cpu.tick();
        // Ensure that nothing was written, and EEPE bit is clear
        expect(cpu.cycles, equals(8));
        expect(eepromBackend.memory[15], equals(0xff));
        expect(cpu.data[EECR] & EEPE, equals(0));
      });

      test('should skip the write if another write is already in progress', () {
        final cpu = CPU(Uint16List(0x1000));
        final eepromBackend = EEPROMMemoryBackend(1024);
        AVREEPROM(cpu, eepromBackend);

        // Write 0x55 to address 15
        cpu.writeData(EEDR, 0x55);
        cpu.writeData(EEARL, 15);
        cpu.writeData(EEARH, 0);
        cpu.writeData(EECR, EEMPE);
        cpu.writeData(EECR, EEPE);
        cpu.tick();
        expect(cpu.cycles, equals(2));

        // Write 0x66 to address 16 (first write is still in progress)
        cpu.writeData(EEDR, 0x66);
        cpu.writeData(EEARL, 16);
        cpu.writeData(EEARH, 0);
        cpu.writeData(EECR, EEMPE);
        cpu.writeData(EECR, EEPE);
        cpu.tick();

        // Ensure that second write didn't happen
        expect(cpu.cycles, equals(2));
        expect(eepromBackend.memory[15], equals(0x55));
        expect(eepromBackend.memory[16], equals(0xff));
      });

      test('should write two bytes sucessfully', () {
        final cpu = CPU(Uint16List(0x1000));
        final eepromBackend = EEPROMMemoryBackend(1024);
        AVREEPROM(cpu, eepromBackend);

        // Write 0x55 to address 15
        cpu.writeData(EEDR, 0x55);
        cpu.writeData(EEARL, 15);
        cpu.writeData(EEARH, 0);
        cpu.writeData(EECR, EEMPE);
        cpu.writeData(EECR, EEPE);
        cpu.tick();
        expect(cpu.cycles, equals(2));

        // wait long enough time for the first write to finish
        cpu.cycles += 10000000;
        cpu.tick();

        // Write 0x66 to address 16
        cpu.writeData(EEDR, 0x66);
        cpu.writeData(EEARL, 16);
        cpu.writeData(EEARH, 0);
        cpu.writeData(EECR, EEMPE);
        cpu.writeData(EECR, EEPE);
        cpu.tick();

        // Ensure both writes took place
        expect(cpu.cycles, equals(10000004));
        expect(eepromBackend.memory[15], equals(0x55));
        expect(eepromBackend.memory[16], equals(0x66));
      });
    });

    group('EEPROM erase', () {
      test('should only erase the memory when EEPM0 is high', () {
        // We subtract 0x20 to translate from RAM address space to I/O register space
        final asm = asmProgram('''
            ; register addresses
            _REPLACE EEARL, ${EEARL - 0x20}
            _REPLACE EEDR, ${EEDR - 0x20}
            _REPLACE EECR, ${EECR - 0x20}

            LDI r16, 0x55
            OUT EEDR, r16
            LDI r16, 9
            OUT EEARL, r16
            SBI EECR, 4     ; EECR |= EEPM0
            SBI EECR, 2     ; EECR |= EEMPE
            SBI EECR, 1     ; EECR |= EEPE
          ''');

        final cpu = CPU(asm.program);
        final eepromBackend = EEPROMMemoryBackend(1024);
        AVREEPROM(cpu, eepromBackend);
        eepromBackend.memory[9] = 0x22;

        final runner = TestProgramRunner(cpu);
        runner.runInstructions(asm.instructionCount);

        expect(eepromBackend.memory[9], equals(0xff));
      });
    });
  });
}
