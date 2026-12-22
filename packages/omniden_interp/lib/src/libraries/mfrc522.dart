/// The MFRC522 library, version 1.4.12: the RC522 RFID reader over SPI.
/// The calls are the library's own, ported line by line: each one reads
/// and writes the reader chip's registers over the board's SPI bus, so the
/// reader part answers it exactly as it answers the compiled library.
///
/// API and code from
/// https://github.com/miguelbalboa/rfid/blob/1.4.12/src/MFRC522.h and
/// https://github.com/miguelbalboa/rfid/blob/1.4.12/src/MFRC522.cpp
library;

import '../core_lib.dart' show SerialPort;
import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';

/// The chip's registers, already shifted into the SPI address byte, as the
/// library's `PCD_Register` enum holds them.
abstract final class Rc522Reg {
  static const command = 0x01 << 1;
  static const comIEn = 0x02 << 1;
  static const divIEn = 0x03 << 1;
  static const comIrq = 0x04 << 1;
  static const divIrq = 0x05 << 1;
  static const error = 0x06 << 1;
  static const status1 = 0x07 << 1;
  static const status2 = 0x08 << 1;
  static const fifoData = 0x09 << 1;
  static const fifoLevel = 0x0A << 1;
  static const waterLevel = 0x0B << 1;
  static const control = 0x0C << 1;
  static const bitFraming = 0x0D << 1;
  static const coll = 0x0E << 1;
  static const mode = 0x11 << 1;
  static const txMode = 0x12 << 1;
  static const rxMode = 0x13 << 1;
  static const txControl = 0x14 << 1;
  static const txAsk = 0x15 << 1;
  static const txSel = 0x16 << 1;
  static const rxSel = 0x17 << 1;
  static const rxThreshold = 0x18 << 1;
  static const demod = 0x19 << 1;
  static const mfTx = 0x1C << 1;
  static const mfRx = 0x1D << 1;
  static const serialSpeed = 0x1F << 1;
  static const crcResultH = 0x21 << 1;
  static const crcResultL = 0x22 << 1;
  static const modWidth = 0x24 << 1;
  static const rfCfg = 0x26 << 1;
  static const gsN = 0x27 << 1;
  static const cwGsP = 0x28 << 1;
  static const modGsP = 0x29 << 1;
  static const tMode = 0x2A << 1;
  static const tPrescaler = 0x2B << 1;
  static const tReloadH = 0x2C << 1;
  static const tReloadL = 0x2D << 1;
  static const tCounterH = 0x2E << 1;
  static const tCounterL = 0x2F << 1;
  static const testSel1 = 0x31 << 1;
  static const testSel2 = 0x32 << 1;
  static const testPinEn = 0x33 << 1;
  static const testPinValue = 0x34 << 1;
  static const testBus = 0x35 << 1;
  static const autoTest = 0x36 << 1;
  static const version = 0x37 << 1;
  static const analogTest = 0x38 << 1;
  static const testDac1 = 0x39 << 1;
  static const testDac2 = 0x3A << 1;
  static const testAdc = 0x3B << 1;
}

/// `PCD_Command`, `PICC_Command`, `StatusCode` and `PICC_Type`.
abstract final class Rc522 {
  static const idle = 0x00, mem = 0x01, generateRandomId = 0x02;
  static const calcCrc = 0x03, transmit = 0x04, noCmdChange = 0x07;
  static const receive = 0x08, transceive = 0x0C, mfAuthent = 0x0E;
  static const softReset = 0x0F;

  static const reqa = 0x26, wupa = 0x52, ct = 0x88, selCl1 = 0x93;
  static const selCl2 = 0x95, selCl3 = 0x97, hlta = 0x50, rats = 0xE0;
  static const authKeyA = 0x60, authKeyB = 0x61, mfRead = 0x30;
  static const mfWrite = 0xA0, mfDecrement = 0xC0, mfIncrement = 0xC1;
  static const mfRestore = 0xC2, mfTransfer = 0xB0, ulWrite = 0xA2;
  static const mfAck = 0xA, mfKeySize = 6;

  static const ok = 0, error = 1, collision = 2, timeout = 3, noRoom = 4;
  static const internalError = 5, invalid = 6, crcWrong = 7, nack = 0xff;

  static const typeUnknown = 0, typeIso14443_4 = 1, typeIso18092 = 2;
  static const typeMifareMini = 3, typeMifare1k = 4, typeMifare4k = 5;
  static const typeMifareUl = 6, typeMifarePlus = 7;
  static const typeMifareDesfire = 8, typeTnp3xxx = 9;
  static const typeNotComplete = 0xff;

  /// The self test's expected FIFO for a version 2.0 chip,
  /// `MFRC522_firmware_referenceV2_0`.
  static const selfTestV2 = [
    0x00, 0xEB, 0x66, 0xBA, 0x57, 0xBF, 0x23, 0x95, //
    0xD0, 0xE3, 0x0D, 0x3D, 0x27, 0x89, 0x5C, 0xDE,
    0x9D, 0x3B, 0xA7, 0x00, 0x21, 0x5B, 0x89, 0x82,
    0x51, 0x3A, 0xEB, 0x02, 0x0C, 0xA5, 0x00, 0x49,
    0x7C, 0x84, 0x4D, 0xB3, 0xCC, 0xD2, 0x1B, 0x81,
    0x5D, 0x48, 0x76, 0xD5, 0x71, 0x61, 0x21, 0xA9,
    0x86, 0x96, 0x83, 0x38, 0xCF, 0x9D, 0x5B, 0x6D,
    0xDC, 0x15, 0xBA, 0x3E, 0x7D, 0x95, 0x3B, 0x2F,
  ];

  static String statusName(int code) => switch (code) {
    ok => 'Success.',
    error => 'Error in communication.',
    collision => 'Collision detected.',
    timeout => 'Timeout in communication.',
    noRoom => 'A buffer is not big enough.',
    internalError => 'Internal error in the code. Should not happen.',
    invalid => 'Invalid argument.',
    crcWrong => 'The CRC_A does not match.',
    nack => 'A MIFARE PICC responded with NAK.',
    _ => 'Unknown error',
  };

  static int typeOf(int sak) => switch (sak & 0x7F) {
    0x04 => typeNotComplete,
    0x09 => typeMifareMini,
    0x08 => typeMifare1k,
    0x18 => typeMifare4k,
    0x00 => typeMifareUl,
    0x10 || 0x11 => typeMifarePlus,
    0x01 => typeTnp3xxx,
    0x20 => typeIso14443_4,
    0x40 => typeIso18092,
    _ => typeUnknown,
  };

  static String typeName(int type) => switch (type) {
    typeIso14443_4 => 'PICC compliant with ISO/IEC 14443-4',
    typeIso18092 => 'PICC compliant with ISO/IEC 18092 (NFC)',
    typeMifareMini => 'MIFARE Mini, 320 bytes',
    typeMifare1k => 'MIFARE 1KB',
    typeMifare4k => 'MIFARE 4KB',
    typeMifareUl => 'MIFARE Ultralight or Ultralight C',
    typeMifarePlus => 'MIFARE Plus',
    typeMifareDesfire => 'MIFARE DESFire',
    typeTnp3xxx => 'MIFARE TNP3XXX',
    typeNotComplete => 'SAK indicates UID is not complete.',
    _ => 'Unknown type',
  };
}

/// `MFRC522::Uid`: size, uidByte[10] and sak.
class Rc522Uid implements NativeObject {
  @override
  final List<Object?> slots = [0, zeroBytes(10), 0];

  int get size => slots[0] as int;
  set size(int v) => slots[0] = v & 0xFF;
  List<Object?> get bytes => slots[1] as List<Object?>;
  int byte(int i) => (bytes[i] as int) & 0xFF;
  set sak(int v) => slots[2] = v & 0xFF;
  int get sak => slots[2] as int;
}

/// `MFRC522::MIFARE_Key`: keyByte[6].
class Rc522Key implements NativeObject {
  @override
  final List<Object?> slots = [zeroBytes(6)];
  List<Object?> get bytes => slots[0] as List<Object?>;
}

/// A byte buffer the port works on: a sketch array through a pointer, or a
/// list of its own.
class Rc522Buf {
  Rc522Buf(this.ptr);
  Rc522Buf.of(int n) : ptr = Ptr(List<Object?>.filled(n, 0), 0);
  final Ptr ptr;
  int operator [](int i) => (ptr.plus(i).read(null) as int) & 0xFF;
  void operator []=(int i, int v) => ptr.plus(i).write(v & 0xFF, null);
  Rc522Buf at(int i) => Rc522Buf(ptr.plus(i));
}

/// A `byte *` out-parameter: a sketch variable, or one of the port's own.
class Rc522Byte {
  Rc522Byte(this.ptr);
  Rc522Byte.of(int v) : ptr = Ptr([v], 0);
  final Ptr ptr;
  int get v => (ptr.read(null) as int) & 0xFF;
  set v(int x) => ptr.write(x & 0xFF, null);
}

class Mfrc522Model implements NativeObject {
  Mfrc522Model(this.m, this.cs, this.rst);
  final Machine m;
  int cs;
  int rst;
  final Rc522Uid uid = Rc522Uid();

  @override
  late final List<Object?> slots = [uid];

  static const unusedPin = 0xFF;

  /// MFRC522_SPICLOCK: the library talks to the chip at 4 MHz.
  static const spiClockHz = 4000000;

  /// The time one register access takes on a 4 MHz bus, with the select
  /// line's set-up.
  static const _accessUs = 4;

  /// What one turn round a polling loop costs, as `yield()` does.
  static const _pollUs = 100;

  // ------------------------------------------------------ register access

  void writeReg(int reg, int value) {
    m.sync();
    final hal = m.hal;
    // SPI.beginTransaction(SPISettings(MFRC522_SPICLOCK, MSBFIRST, SPI_MODE0)).
    hal.spiSettings(spiClockHz, msbFirst: true, mode: 0);
    hal.digitalWrite(cs, false);
    hal.spiTransfer(reg & 0x7E);
    hal.spiTransfer(value & 0xFF);
    hal.digitalWrite(cs, true);
    m.advance(_accessUs);
  }

  void writeRegs(int reg, int count, Rc522Buf values) {
    m.sync();
    final hal = m.hal;
    // SPI.beginTransaction(SPISettings(MFRC522_SPICLOCK, MSBFIRST, SPI_MODE0)).
    hal.spiSettings(spiClockHz, msbFirst: true, mode: 0);
    hal.digitalWrite(cs, false);
    hal.spiTransfer(reg & 0x7E);
    for (var i = 0; i < count; i++) {
      hal.spiTransfer(values[i]);
    }
    hal.digitalWrite(cs, true);
    m.advance(_accessUs + count);
  }

  int readReg(int reg) {
    m.sync();
    final hal = m.hal;
    // SPI.beginTransaction(SPISettings(MFRC522_SPICLOCK, MSBFIRST, SPI_MODE0)).
    hal.spiSettings(spiClockHz, msbFirst: true, mode: 0);
    hal.digitalWrite(cs, false);
    hal.spiTransfer(0x80 | reg);
    final v = hal.spiTransfer(0) & 0xFF;
    hal.digitalWrite(cs, true);
    m.advance(_accessUs);
    return v;
  }

  void readRegs(int reg, int count, Rc522Buf values, int rxAlign) {
    if (count == 0) return;
    m.sync();
    final hal = m.hal;
    final address = 0x80 | reg;
    var index = 0;
    // SPI.beginTransaction(SPISettings(MFRC522_SPICLOCK, MSBFIRST, SPI_MODE0)).
    hal.spiSettings(spiClockHz, msbFirst: true, mode: 0);
    hal.digitalWrite(cs, false);
    count--;
    hal.spiTransfer(address);
    if (rxAlign != 0) {
      final mask = (0xFF << rxAlign) & 0xFF;
      final value = hal.spiTransfer(address);
      values[0] = (values[0] & ~mask) | (value & mask);
      index++;
    }
    while (index < count) {
      values[index] = hal.spiTransfer(address);
      index++;
    }
    values[index] = hal.spiTransfer(0);
    hal.digitalWrite(cs, true);
    m.advance(_accessUs + count);
  }

  void setBits(int reg, int mask) => writeReg(reg, readReg(reg) | mask);
  void clearBits(int reg, int mask) => writeReg(reg, readReg(reg) & ~mask);

  int calculateCrc(Rc522Buf data, int length, Rc522Buf result) {
    writeReg(Rc522Reg.command, Rc522.idle);
    writeReg(Rc522Reg.divIrq, 0x04);
    writeReg(Rc522Reg.fifoLevel, 0x80);
    writeRegs(Rc522Reg.fifoData, length, data);
    writeReg(Rc522Reg.command, Rc522.calcCrc);
    final deadline = m.millis32 + 89;
    do {
      final n = readReg(Rc522Reg.divIrq);
      if (n & 0x04 != 0) {
        writeReg(Rc522Reg.command, Rc522.idle);
        result[0] = readReg(Rc522Reg.crcResultL);
        result[1] = readReg(Rc522Reg.crcResultH);
        return Rc522.ok;
      }
      m.advance(_pollUs);
    } while (m.millis32 < deadline);
    return Rc522.timeout;
  }

  // --------------------------------------------------------------- set up

  void init() {
    var hardReset = false;
    final hal = m.hal;
    m.sync();
    hal.pinMode(cs, PinMode.output);
    hal.digitalWrite(cs, true);
    if (rst != unusedPin) {
      hal.pinMode(rst, PinMode.input);
      if (!hal.digitalRead(rst)) {
        hal.pinMode(rst, PinMode.output);
        hal.digitalWrite(rst, false);
        m.advance(2);
        hal.digitalWrite(rst, true);
        m.advance(50000);
        hardReset = true;
      }
    }
    if (!hardReset) reset();
    writeReg(Rc522Reg.txMode, 0x00);
    writeReg(Rc522Reg.rxMode, 0x00);
    writeReg(Rc522Reg.modWidth, 0x26);
    writeReg(Rc522Reg.tMode, 0x80);
    writeReg(Rc522Reg.tPrescaler, 0xA9);
    writeReg(Rc522Reg.tReloadH, 0x03);
    writeReg(Rc522Reg.tReloadL, 0xE8);
    writeReg(Rc522Reg.txAsk, 0x40);
    writeReg(Rc522Reg.mode, 0x3D);
    antennaOn();
  }

  void reset() {
    writeReg(Rc522Reg.command, Rc522.softReset);
    var count = 0;
    do {
      m.advance(50000);
    } while (readReg(Rc522Reg.command) & (1 << 4) != 0 && ++count < 3);
  }

  void antennaOn() {
    final value = readReg(Rc522Reg.txControl);
    if (value & 0x03 != 0x03) writeReg(Rc522Reg.txControl, value | 0x03);
  }

  void antennaOff() => clearBits(Rc522Reg.txControl, 0x03);

  int antennaGain() => readReg(Rc522Reg.rfCfg) & (0x07 << 4);

  void setAntennaGain(int mask) {
    if (antennaGain() != mask) {
      clearBits(Rc522Reg.rfCfg, 0x07 << 4);
      setBits(Rc522Reg.rfCfg, mask & (0x07 << 4));
    }
  }

  bool selfTest() {
    reset();
    writeReg(Rc522Reg.fifoLevel, 0x80);
    writeRegs(Rc522Reg.fifoData, 25, Rc522Buf.of(25));
    writeReg(Rc522Reg.command, Rc522.mem);
    writeReg(Rc522Reg.autoTest, 0x09);
    writeReg(Rc522Reg.fifoData, 0x00);
    writeReg(Rc522Reg.command, Rc522.calcCrc);
    for (var i = 0; i < 0xFF; i++) {
      if (readReg(Rc522Reg.fifoLevel) >= 64) break;
    }
    writeReg(Rc522Reg.command, Rc522.idle);
    final result = Rc522Buf.of(64);
    readRegs(Rc522Reg.fifoData, 64, result, 0);
    writeReg(Rc522Reg.autoTest, 0x00);
    final version = readReg(Rc522Reg.version);
    if (version != 0x92) return false;
    for (var i = 0; i < 64; i++) {
      if (result[i] != Rc522.selfTestV2[i]) return false;
    }
    init();
    return true;
  }

  void softPowerDown() =>
      writeReg(Rc522Reg.command, readReg(Rc522Reg.command) | (1 << 4));

  void softPowerUp() {
    writeReg(Rc522Reg.command, readReg(Rc522Reg.command) & ~(1 << 4));
    final timeout = m.millis32 + 500;
    while (m.millis32 <= timeout) {
      if (readReg(Rc522Reg.command) & (1 << 4) == 0) break;
      m.advance(_pollUs);
    }
  }

  // ------------------------------------------------------ talking to a card

  int transceive(
    Rc522Buf send,
    int sendLen,
    Rc522Buf? back,
    Rc522Byte? backLen, {
    Rc522Byte? validBits,
    int rxAlign = 0,
    bool checkCrc = false,
  }) => communicate(
    Rc522.transceive,
    0x30,
    send,
    sendLen,
    back,
    backLen,
    validBits: validBits,
    rxAlign: rxAlign,
    checkCrc: checkCrc,
  );

  int communicate(
    int command,
    int waitIrq,
    Rc522Buf send,
    int sendLen,
    Rc522Buf? back,
    Rc522Byte? backLen, {
    Rc522Byte? validBits,
    int rxAlign = 0,
    bool checkCrc = false,
  }) {
    final txLastBits = validBits?.v ?? 0;
    final bitFraming = (rxAlign << 4) + txLastBits;
    writeReg(Rc522Reg.command, Rc522.idle);
    writeReg(Rc522Reg.comIrq, 0x7F);
    writeReg(Rc522Reg.fifoLevel, 0x80);
    writeRegs(Rc522Reg.fifoData, sendLen, send);
    writeReg(Rc522Reg.bitFraming, bitFraming);
    writeReg(Rc522Reg.command, command);
    if (command == Rc522.transceive) setBits(Rc522Reg.bitFraming, 0x80);
    final deadline = m.millis32 + 36;
    var completed = false;
    do {
      final n = readReg(Rc522Reg.comIrq);
      if (n & waitIrq != 0) {
        completed = true;
        break;
      }
      if (n & 0x01 != 0) return Rc522.timeout;
      m.advance(_pollUs);
    } while (m.millis32 < deadline);
    if (!completed) return Rc522.timeout;
    final errorReg = readReg(Rc522Reg.error);
    if (errorReg & 0x13 != 0) return Rc522.error;
    var valid = 0;
    if (back != null && backLen != null) {
      final n = readReg(Rc522Reg.fifoLevel);
      if (n > backLen.v) return Rc522.noRoom;
      backLen.v = n;
      readRegs(Rc522Reg.fifoData, n, back, rxAlign);
      valid = readReg(Rc522Reg.control) & 0x07;
      if (validBits != null) validBits.v = valid;
    }
    if (errorReg & 0x08 != 0) return Rc522.collision;
    if (back != null && backLen != null && checkCrc) {
      if (backLen.v == 1 && valid == 4) return Rc522.nack;
      if (backLen.v < 2 || valid != 0) return Rc522.crcWrong;
      final control = Rc522Buf.of(2);
      final status = calculateCrc(back, backLen.v - 2, control);
      if (status != Rc522.ok) return status;
      if (back[backLen.v - 2] != control[0] ||
          back[backLen.v - 1] != control[1]) {
        return Rc522.crcWrong;
      }
    }
    return Rc522.ok;
  }

  int requestOrWakeup(int command, Rc522Buf? atqa, Rc522Byte size) {
    if (atqa == null || size.v < 2) return Rc522.noRoom;
    clearBits(Rc522Reg.coll, 0x80);
    final validBits = Rc522Byte.of(7);
    final status = transceive(
      Rc522Buf(Ptr([command], 0)),
      1,
      atqa,
      size,
      validBits: validBits,
    );
    if (status != Rc522.ok) return status;
    if (size.v != 2 || validBits.v != 0) return Rc522.error;
    return Rc522.ok;
  }

  int select(Rc522Uid uid, int validBits) {
    var cascadeLevel = 1;
    final buffer = Rc522Buf.of(9);
    var uidIndex = 0;
    var useCascadeTag = false;
    Rc522Buf responseBuffer;
    int responseLength;
    if (validBits > 80) return Rc522.invalid;
    clearBits(Rc522Reg.coll, 0x80);
    var uidComplete = false;
    var txLastBits = 0;
    while (!uidComplete) {
      switch (cascadeLevel) {
        case 1:
          buffer[0] = Rc522.selCl1;
          uidIndex = 0;
          useCascadeTag = validBits != 0 && uid.size > 4;
        case 2:
          buffer[0] = Rc522.selCl2;
          uidIndex = 3;
          useCascadeTag = validBits != 0 && uid.size > 7;
        case 3:
          buffer[0] = Rc522.selCl3;
          uidIndex = 6;
          useCascadeTag = false;
        default:
          return Rc522.internalError;
      }
      var known = validBits - 8 * uidIndex;
      if (known < 0) known = 0;
      var index = 2;
      if (useCascadeTag) buffer[index++] = Rc522.ct;
      var toCopy = known ~/ 8 + (known % 8 != 0 ? 1 : 0);
      if (toCopy != 0) {
        final maxBytes = useCascadeTag ? 3 : 4;
        if (toCopy > maxBytes) toCopy = maxBytes;
        for (var k = 0; k < toCopy; k++) {
          buffer[index++] = uid.byte(uidIndex + k);
        }
      }
      if (useCascadeTag) known += 8;
      var selectDone = false;
      while (true) {
        int bufferUsed;
        if (known >= 32) {
          buffer[1] = 0x70;
          buffer[6] = buffer[2] ^ buffer[3] ^ buffer[4] ^ buffer[5];
          final r = calculateCrc(buffer, 7, buffer.at(7));
          if (r != Rc522.ok) return r;
          txLastBits = 0;
          bufferUsed = 9;
          responseBuffer = buffer.at(6);
          responseLength = 3;
        } else {
          txLastBits = known % 8;
          final count = known ~/ 8;
          index = 2 + count;
          buffer[1] = (index << 4) + txLastBits;
          bufferUsed = index + (txLastBits != 0 ? 1 : 0);
          responseBuffer = buffer.at(index);
          responseLength = 9 - index;
        }
        final rxAlign = txLastBits;
        writeReg(Rc522Reg.bitFraming, (rxAlign << 4) + txLastBits);
        final len = Rc522Byte.of(responseLength);
        final bits = Rc522Byte.of(txLastBits);
        final result = transceive(
          buffer,
          bufferUsed,
          responseBuffer,
          len,
          validBits: bits,
          rxAlign: rxAlign,
        );
        responseLength = len.v;
        txLastBits = bits.v;
        if (result == Rc522.collision) {
          final collReg = readReg(Rc522Reg.coll);
          if (collReg & 0x20 != 0) return Rc522.collision;
          var pos = collReg & 0x1F;
          if (pos == 0) pos = 32;
          if (pos <= known) return Rc522.internalError;
          known = pos;
          final count = known % 8;
          final checkBit = (known - 1) % 8;
          index = 1 + known ~/ 8 + (count != 0 ? 1 : 0);
          buffer[index] = buffer[index] | (1 << checkBit);
        } else if (result != Rc522.ok) {
          return result;
        } else if (known >= 32) {
          selectDone = true;
        } else {
          known = 32;
        }
        if (selectDone) break;
      }
      index = buffer[2] == Rc522.ct ? 3 : 2;
      toCopy = buffer[2] == Rc522.ct ? 3 : 4;
      for (var k = 0; k < toCopy; k++) {
        uid.bytes[uidIndex + k] = buffer[index++];
      }
      if (responseLength != 3 || txLastBits != 0) return Rc522.error;
      final r = calculateCrc(responseBuffer, 1, buffer.at(2));
      if (r != Rc522.ok) return r;
      if (buffer[2] != responseBuffer[1] || buffer[3] != responseBuffer[2]) {
        return Rc522.crcWrong;
      }
      if (responseBuffer[0] & 0x04 != 0) {
        cascadeLevel++;
      } else {
        uidComplete = true;
        uid.sak = responseBuffer[0];
      }
    }
    uid.size = 3 * cascadeLevel + 1;
    return Rc522.ok;
  }

  int haltA() {
    final buffer = Rc522Buf.of(4);
    buffer[0] = Rc522.hlta;
    buffer[1] = 0;
    final r = calculateCrc(buffer, 2, buffer.at(2));
    if (r != Rc522.ok) return r;
    final result = transceive(buffer, 4, null, null);
    if (result == Rc522.timeout) return Rc522.ok;
    if (result == Rc522.ok) return Rc522.error;
    return result;
  }

  int authenticate(int command, int block, Rc522Key key, Rc522Uid uid) {
    final send = Rc522Buf.of(12);
    send[0] = command;
    send[1] = block;
    for (var i = 0; i < 6; i++) {
      send[2 + i] = (key.bytes[i] as int) & 0xFF;
    }
    for (var i = 0; i < 4; i++) {
      send[8 + i] = uid.byte(i + uid.size - 4);
    }
    return communicate(Rc522.mfAuthent, 0x10, send, 12, null, null);
  }

  void stopCrypto1() => clearBits(Rc522Reg.status2, 0x08);

  int mifareRead(int block, Rc522Buf? buffer, Rc522Byte size) {
    if (buffer == null || size.v < 18) return Rc522.noRoom;
    buffer[0] = Rc522.mfRead;
    buffer[1] = block;
    final r = calculateCrc(buffer, 2, buffer.at(2));
    if (r != Rc522.ok) return r;
    return transceive(buffer, 4, buffer, size, checkCrc: true);
  }

  int mifareWrite(int block, Rc522Buf? buffer, int size) {
    if (buffer == null || size < 16) return Rc522.invalid;
    final cmd = Rc522Buf.of(2);
    cmd[0] = Rc522.mfWrite;
    cmd[1] = block;
    var r = mifareTransceive(cmd, 2);
    if (r != Rc522.ok) return r;
    r = mifareTransceive(buffer, size);
    return r;
  }

  int ultralightWrite(int page, Rc522Buf? buffer, int size) {
    if (buffer == null || size < 4) return Rc522.invalid;
    final cmd = Rc522Buf.of(6);
    cmd[0] = Rc522.ulWrite;
    cmd[1] = page;
    for (var i = 0; i < 4; i++) {
      cmd[2 + i] = buffer[i];
    }
    return mifareTransceive(cmd, 6);
  }

  int twoStep(int command, int block, int data) {
    final cmd = Rc522Buf.of(2);
    cmd[0] = command;
    cmd[1] = block;
    final r = mifareTransceive(cmd, 2);
    if (r != Rc522.ok) return r;
    final value = Rc522Buf.of(4);
    for (var i = 0; i < 4; i++) {
      value[i] = (data >> (8 * i)) & 0xFF;
    }
    return mifareTransceive(value, 4, acceptTimeout: true);
  }

  int transfer(int block) {
    final cmd = Rc522Buf.of(2);
    cmd[0] = Rc522.mfTransfer;
    cmd[1] = block;
    return mifareTransceive(cmd, 2);
  }

  int getValue(int block, Ptr value) {
    final buffer = Rc522Buf.of(18);
    final size = Rc522Byte.of(18);
    final status = mifareRead(block, buffer, size);
    if (status == Rc522.ok) {
      value.write(
        (buffer[3] << 24 | buffer[2] << 16 | buffer[1] << 8 | buffer[0])
            .toSigned(32),
        null,
      );
    }
    return status;
  }

  int setValue(int block, int value) {
    final b = Rc522Buf.of(18);
    for (var i = 0; i < 4; i++) {
      final v = (value >> (8 * i)) & 0xFF;
      b[i] = v;
      b[8 + i] = v;
      b[4 + i] = ~v;
    }
    b[12] = block;
    b[14] = block;
    b[13] = ~block;
    b[15] = ~block;
    return mifareWrite(block, b, 16);
  }

  int mifareTransceive(
    Rc522Buf send,
    int sendLen, {
    bool acceptTimeout = false,
  }) {
    if (sendLen > 16) return Rc522.invalid;
    final cmd = Rc522Buf.of(18);
    for (var i = 0; i < sendLen; i++) {
      cmd[i] = send[i];
    }
    var r = calculateCrc(cmd, sendLen, cmd.at(sendLen));
    if (r != Rc522.ok) return r;
    sendLen += 2;
    final size = Rc522Byte.of(18);
    final validBits = Rc522Byte.of(0);
    r = communicate(
      Rc522.transceive,
      0x30,
      cmd,
      sendLen,
      cmd,
      size,
      validBits: validBits,
    );
    if (acceptTimeout && r == Rc522.timeout) return Rc522.ok;
    if (r != Rc522.ok) return r;
    if (size.v != 1 || validBits.v != 4) return Rc522.error;
    if (cmd[0] != Rc522.mfAck) return Rc522.nack;
    return Rc522.ok;
  }

  bool isNewCardPresent() {
    final atqa = Rc522Buf.of(2);
    final size = Rc522Byte.of(2);
    writeReg(Rc522Reg.txMode, 0x00);
    writeReg(Rc522Reg.rxMode, 0x00);
    writeReg(Rc522Reg.modWidth, 0x26);
    final r = requestOrWakeup(Rc522.reqa, atqa, size);
    return r == Rc522.ok || r == Rc522.collision;
  }

  bool readCardSerial() => select(uid, 0) == Rc522.ok;

  String versionText() {
    final v = readReg(Rc522Reg.version);
    final b = StringBuffer(
      'Firmware Version: 0x${v.toRadixString(16).toUpperCase()}',
    );
    b.write(switch (v) {
      0x88 => ' = (clone)',
      0x90 => ' = v0.0',
      0x91 => ' = v1.0',
      0x92 => ' = v2.0',
      0x12 => ' = counterfeit chip',
      _ => ' = (unknown)',
    });
    b.write('\r\n');
    if (v == 0x00 || v == 0xFF) {
      b.write(
        'WARNING: Communication failure, is the MFRC522 properly connected?\r\n',
      );
    }
    return b.toString();
  }

  /// PICC_DumpDetailsToSerial: the UID, the SAK and the card type.
  String detailsText(Rc522Uid u) {
    final b = StringBuffer('Card UID:');
    for (var i = 0; i < u.size; i++) {
      final x = u.byte(i);
      b.write(x < 0x10 ? ' 0' : ' ');
      b.write(x.toRadixString(16).toUpperCase());
    }
    b.write('\r\nCard SAK: ');
    if (u.sak < 0x10) b.write('0');
    b.write('${u.sak.toRadixString(16).toUpperCase()}\r\n');
    b.write('PICC type: ${Rc522.typeName(Rc522.typeOf(u.sak))}\r\n');
    return b.toString();
  }

  // ------------------------------------------------ the dumps to Serial

  void _out(String text) => SerialPort(m, 0).write(text);

  static String _hex2(int v) =>
      '${v < 0x10 ? ' 0' : ' '}${v.toRadixString(16).toUpperCase()}';

  /// PICC_DumpToSerial: the details, then the memory with the transport
  /// key for a MIFARE Classic, or the pages of an Ultralight, then HaltA.
  void dumpToSerial(Rc522Uid u) {
    final key = Rc522Key();
    _out(detailsText(u));
    final type = Rc522.typeOf(u.sak);
    switch (type) {
      case Rc522.typeMifareMini || Rc522.typeMifare1k || Rc522.typeMifare4k:
        for (var i = 0; i < 6; i++) {
          key.bytes[i] = 0xFF;
        }
        dumpClassic(u, type, key);
      case Rc522.typeMifareUl:
        dumpUltralight();
      case Rc522.typeIso14443_4 ||
          Rc522.typeMifareDesfire ||
          Rc522.typeIso18092 ||
          Rc522.typeMifarePlus ||
          Rc522.typeTnp3xxx:
        _out('Dumping memory contents not implemented for that PICC type.\r\n');
    }
    _out('\r\n');
    haltA();
  }

  /// PICC_DumpMifareClassicToSerial: every sector, the last first.
  void dumpClassic(Rc522Uid u, int type, Rc522Key key) {
    final sectors = switch (type) {
      Rc522.typeMifareMini => 5,
      Rc522.typeMifare1k => 16,
      Rc522.typeMifare4k => 40,
      _ => 0,
    };
    if (sectors != 0) {
      _out(
        'Sector Block   0  1  2  3   4  5  6  7   8  9 10 11  12 13 14 15  AccessBits\r\n',
      );
      for (var i = sectors - 1; i >= 0; i--) {
        dumpSector(u, key, i);
      }
    }
    haltA();
    stopCrypto1();
  }

  /// PICC_DumpMifareClassicSectorToSerial: the sector's blocks, its
  /// trailer first, each with its access bits and a value block's value.
  void dumpSector(Rc522Uid u, Rc522Key key, int sector) {
    int firstBlock, blocks;
    if (sector < 32) {
      blocks = 4;
      firstBlock = sector * blocks;
    } else if (sector < 40) {
      blocks = 16;
      firstBlock = 128 + (sector - 32) * blocks;
    } else {
      return;
    }
    final buffer = Rc522Buf.of(18);
    var isTrailer = true;
    var invertedError = false;
    final g = List.filled(4, 0);
    for (var offset = blocks - 1; offset >= 0; offset--) {
      final addr = firstBlock + offset;
      final line = StringBuffer();
      if (isTrailer) {
        line.write(sector < 10 ? '   ' : '  ');
        line.write('$sector   ');
      } else {
        line.write('       ');
      }
      line.write(addr < 10 ? '   ' : (addr < 100 ? '  ' : ' '));
      line.write('$addr  ');
      _out(line.toString());
      line.clear();
      if (isTrailer) {
        final status = authenticate(Rc522.authKeyA, firstBlock, key, u);
        if (status != Rc522.ok) {
          _out('PCD_Authenticate() failed: ${Rc522.statusName(status)}\r\n');
          return;
        }
      }
      final count = Rc522Byte.of(18);
      final status = mifareRead(addr, buffer, count);
      if (status != Rc522.ok) {
        _out('MIFARE_Read() failed: ${Rc522.statusName(status)}\r\n');
        continue;
      }
      for (var i = 0; i < 16; i++) {
        line.write(_hex2(buffer[i]));
        if (i % 4 == 3) line.write(' ');
      }
      if (isTrailer) {
        final c1 = buffer[7] >> 4, c2 = buffer[8] & 0xF, c3 = buffer[8] >> 4;
        final c1_ = buffer[6] & 0xF,
            c2_ = buffer[6] >> 4,
            c3_ = buffer[7] & 0xF;
        invertedError =
            c1 != (~c1_ & 0xF) || c2 != (~c2_ & 0xF) || c3 != (~c3_ & 0xF);
        g[0] = ((c1 & 1) << 2) | ((c2 & 1) << 1) | (c3 & 1);
        g[1] = ((c1 & 2) << 1) | (c2 & 2) | ((c3 & 2) >> 1);
        g[2] = (c1 & 4) | ((c2 & 4) >> 1) | ((c3 & 4) >> 2);
        g[3] = ((c1 & 8) >> 1) | ((c2 & 8) >> 2) | ((c3 & 8) >> 3);
        isTrailer = false;
      }
      int group;
      bool firstInGroup;
      if (blocks == 4) {
        group = offset;
        firstInGroup = true;
      } else {
        group = offset ~/ 5;
        firstInGroup = group == 3 || group != (offset + 1) ~/ 5;
      }
      if (firstInGroup) {
        line.write(
          ' [ ${(g[group] >> 2) & 1} ${(g[group] >> 1) & 1} ${g[group] & 1} ] ',
        );
        if (invertedError) line.write(' Inverted access bits did not match! ');
      }
      if (group != 3 && (g[group] == 1 || g[group] == 6)) {
        final value =
            buffer[3] << 24 | buffer[2] << 16 | buffer[1] << 8 | buffer[0];
        line.write(' Value=0x${value.toRadixString(16).toUpperCase()}');
        line.write(' Adr=0x${buffer[12].toRadixString(16).toUpperCase()}');
      }
      line.write('\r\n');
      _out(line.toString());
    }
  }

  /// PICC_DumpMifareUltralightToSerial: pages 0 to 15, four at a read.
  void dumpUltralight() {
    _out('Page  0  1  2  3\r\n');
    final buffer = Rc522Buf.of(18);
    for (var page = 0; page < 16; page += 4) {
      final count = Rc522Byte.of(18);
      final status = mifareRead(page, buffer, count);
      if (status != Rc522.ok) {
        _out('MIFARE_Read() failed: ${Rc522.statusName(status)}\r\n');
        break;
      }
      for (var offset = 0; offset < 4; offset++) {
        final i = page + offset;
        final line = StringBuffer(i < 10 ? '  ' : ' ')..write('$i  ');
        for (var k = 0; k < 4; k++) {
          line.write(_hex2(buffer[4 * offset + k]));
        }
        line.write('\r\n');
        _out(line.toString());
      }
    }
  }
}

Mfrc522Model _r(Object? o) => o as Mfrc522Model;

Rc522Buf? _buf(Object? p) => p == null ? null : Rc522Buf(p as Ptr);

/// The `PCD_Register` names, as `MFRC522::VersionReg`.
const _registers = {
  'CommandReg': Rc522Reg.command, 'ComIEnReg': Rc522Reg.comIEn, //
  'DivIEnReg': Rc522Reg.divIEn, 'ComIrqReg': Rc522Reg.comIrq,
  'DivIrqReg': Rc522Reg.divIrq, 'ErrorReg': Rc522Reg.error,
  'Status1Reg': Rc522Reg.status1, 'Status2Reg': Rc522Reg.status2,
  'FIFODataReg': Rc522Reg.fifoData, 'FIFOLevelReg': Rc522Reg.fifoLevel,
  'WaterLevelReg': Rc522Reg.waterLevel, 'ControlReg': Rc522Reg.control,
  'BitFramingReg': Rc522Reg.bitFraming, 'CollReg': Rc522Reg.coll,
  'ModeReg': Rc522Reg.mode, 'TxModeReg': Rc522Reg.txMode,
  'RxModeReg': Rc522Reg.rxMode, 'TxControlReg': Rc522Reg.txControl,
  'TxASKReg': Rc522Reg.txAsk, 'TxSelReg': Rc522Reg.txSel,
  'RxSelReg': Rc522Reg.rxSel, 'RxThresholdReg': Rc522Reg.rxThreshold,
  'DemodReg': Rc522Reg.demod, 'MfTxReg': Rc522Reg.mfTx,
  'MfRxReg': Rc522Reg.mfRx, 'SerialSpeedReg': Rc522Reg.serialSpeed,
  'CRCResultRegH': Rc522Reg.crcResultH, 'CRCResultRegL': Rc522Reg.crcResultL,
  'ModWidthReg': Rc522Reg.modWidth, 'RFCfgReg': Rc522Reg.rfCfg,
  'GsNReg': Rc522Reg.gsN, 'CWGsPReg': Rc522Reg.cwGsP,
  'ModGsPReg': Rc522Reg.modGsP, 'TModeReg': Rc522Reg.tMode,
  'TPrescalerReg': Rc522Reg.tPrescaler, 'TReloadRegH': Rc522Reg.tReloadH,
  'TReloadRegL': Rc522Reg.tReloadL, 'TCounterValueRegH': Rc522Reg.tCounterH,
  'TCounterValueRegL': Rc522Reg.tCounterL, 'TestSel1Reg': Rc522Reg.testSel1,
  'TestSel2Reg': Rc522Reg.testSel2, 'TestPinEnReg': Rc522Reg.testPinEn,
  'TestPinValueReg': Rc522Reg.testPinValue, 'TestBusReg': Rc522Reg.testBus,
  'AutoTestReg': Rc522Reg.autoTest, 'VersionReg': Rc522Reg.version,
  'AnalogTestReg': Rc522Reg.analogTest, 'TestDAC1Reg': Rc522Reg.testDac1,
  'TestDAC2Reg': Rc522Reg.testDac2, 'TestADCReg': Rc522Reg.testAdc,
};

const _constants = {
  ..._registers,
  'PCD_Idle': Rc522.idle, 'PCD_Mem': Rc522.mem, //
  'PCD_GenerateRandomID': Rc522.generateRandomId, 'PCD_CalcCRC': Rc522.calcCrc,
  'PCD_Transmit': Rc522.transmit, 'PCD_NoCmdChange': Rc522.noCmdChange,
  'PCD_Receive': Rc522.receive, 'PCD_Transceive': Rc522.transceive,
  'PCD_MFAuthent': Rc522.mfAuthent, 'PCD_SoftReset': Rc522.softReset,
  'RxGain_18dB': 0x00, 'RxGain_23dB': 0x10, 'RxGain_18dB_2': 0x20,
  'RxGain_23dB_2': 0x30, 'RxGain_33dB': 0x40, 'RxGain_38dB': 0x50,
  'RxGain_43dB': 0x60, 'RxGain_48dB': 0x70, 'RxGain_min': 0x00,
  'RxGain_avg': 0x40, 'RxGain_max': 0x70,
  'PICC_CMD_REQA': Rc522.reqa, 'PICC_CMD_WUPA': Rc522.wupa,
  'PICC_CMD_CT': Rc522.ct, 'PICC_CMD_SEL_CL1': Rc522.selCl1,
  'PICC_CMD_SEL_CL2': Rc522.selCl2, 'PICC_CMD_SEL_CL3': Rc522.selCl3,
  'PICC_CMD_HLTA': Rc522.hlta, 'PICC_CMD_RATS': Rc522.rats,
  'PICC_CMD_MF_AUTH_KEY_A': Rc522.authKeyA,
  'PICC_CMD_MF_AUTH_KEY_B': Rc522.authKeyB,
  'PICC_CMD_MF_READ': Rc522.mfRead, 'PICC_CMD_MF_WRITE': Rc522.mfWrite,
  'PICC_CMD_MF_DECREMENT': Rc522.mfDecrement,
  'PICC_CMD_MF_INCREMENT': Rc522.mfIncrement,
  'PICC_CMD_MF_RESTORE': Rc522.mfRestore,
  'PICC_CMD_MF_TRANSFER': Rc522.mfTransfer, 'PICC_CMD_UL_WRITE': Rc522.ulWrite,
  'MF_ACK': Rc522.mfAck, 'MF_KEY_SIZE': Rc522.mfKeySize,
  'PICC_TYPE_UNKNOWN': Rc522.typeUnknown,
  'PICC_TYPE_ISO_14443_4': Rc522.typeIso14443_4,
  'PICC_TYPE_ISO_18092': Rc522.typeIso18092,
  'PICC_TYPE_MIFARE_MINI': Rc522.typeMifareMini,
  'PICC_TYPE_MIFARE_1K': Rc522.typeMifare1k,
  'PICC_TYPE_MIFARE_4K': Rc522.typeMifare4k,
  'PICC_TYPE_MIFARE_UL': Rc522.typeMifareUl,
  'PICC_TYPE_MIFARE_PLUS': Rc522.typeMifarePlus,
  'PICC_TYPE_MIFARE_DESFIRE': Rc522.typeMifareDesfire,
  'PICC_TYPE_TNP3XXX': Rc522.typeTnp3xxx,
  'PICC_TYPE_NOT_COMPLETE': Rc522.typeNotComplete,
  'STATUS_OK': Rc522.ok, 'STATUS_ERROR': Rc522.error,
  'STATUS_COLLISION': Rc522.collision, 'STATUS_TIMEOUT': Rc522.timeout,
  'STATUS_NO_ROOM': Rc522.noRoom, 'STATUS_INTERNAL_ERROR': Rc522.internalError,
  'STATUS_INVALID': Rc522.invalid, 'STATUS_CRC_WRONG': Rc522.crcWrong,
  'STATUS_MIFARE_NACK': Rc522.nack,
  'FIFO_SIZE': 64, 'UNUSED_PIN': 0xFF,
};

/// A call taking whole-number arguments and returning a status byte.
NativeFn _status(int n, int Function(Mfrc522Model r, List<Object?> a) f) =>
    NativeFn((c) {
      c.need(n);
      final self = c.selfEv;
      final args = [for (var i = 0; i < n; i++) c.raw(i)];
      return Bound(
        c.t.uchar,
        (s) => f(_r(self(s)), [for (final a in args) a(s)]) & 0xFF,
      );
    });

int _i(Object? v) => (v as int) & 0xFF;

NativeFn _text(String Function(List<Object?> a) f, int n) => NativeFn((c) {
  c.need(n);
  final args = [for (var i = 0; i < n; i++) c.u8(i)];
  return Bound(c.t.string, (s) => f([for (final a in args) a(s)]));
});

final _statics = <String, NativeFn>{
  'GetStatusCodeName': _text((a) => Rc522.statusName(_i(a[0])), 1),
  'PICC_GetTypeName': _text((a) => Rc522.typeName(_i(a[0])), 1),
  'PICC_GetType': NativeFn((c) {
    c.need(1);
    final v = c.u8(0);
    return Bound(c.t.uchar, (s) => Rc522.typeOf(v(s) as int));
  }),
};

final _uidClass = NativeClass(
  'MFRC522::Uid',
  construct: (c) => Bound(c.t.void_, (_) => Rc522Uid()),
  fields: {
    'size': NativeField(0, (t) => t.uchar),
    'uidByte': NativeField(1, (t) => ArrayType(t.uchar, 10)),
    'sak': NativeField(2, (t) => t.uchar),
  },
);

final _keyClass = NativeClass(
  'MFRC522::MIFARE_Key',
  construct: (c) => Bound(c.t.void_, (_) => Rc522Key()),
  fields: {'keyByte': NativeField(0, (t) => ArrayType(t.uchar, 6))},
);

final mfrc522Class = NativeClass(
  'MFRC522',
  construct: (c) {
    c.need(0, 2);
    final m = c.m;
    final ss = m.board.pinNames['SS'] ?? 10;
    final a = c.n > 0 ? c.u8(0) : null;
    final b = c.n > 1 ? c.u8(1) : null;
    return Bound(c.t.void_, (s) {
      if (c.n == 2) return Mfrc522Model(m, a!(s) as int, b!(s) as int);
      if (c.n == 1) return Mfrc522Model(m, ss, a!(s) as int);
      return Mfrc522Model(m, ss, Mfrc522Model.unusedPin);
    });
  },
  constants: _constants,
  fields: {'uid': NativeField(0, (t) => _uidClass.type)},
  statics: _statics,
  methods: {
    ..._statics,
    'PCD_Init': NativeFn((c) {
      c.need(0, 2);
      final self = c.selfEv;
      final a = c.n > 0 ? c.u8(0) : null;
      final b = c.n > 1 ? c.u8(1) : null;
      return voidCall(c, (s) {
        final r = _r(self(s));
        if (c.n == 2) {
          r
            ..cs = a!(s) as int
            ..rst = b!(s) as int;
        } else if (c.n == 1) {
          r
            ..cs = (r.m.board.pinNames['SS'] ?? 10)
            ..rst = a!(s) as int;
        }
        r.init();
      });
    }),
    'PCD_Reset': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _r(self(s)).reset());
    }),
    'PCD_AntennaOn': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _r(self(s)).antennaOn());
    }),
    'PCD_AntennaOff': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _r(self(s)).antennaOff());
    }),
    'PCD_GetAntennaGain': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.uchar, (s) => _r(self(s)).antennaGain());
    }),
    'PCD_SetAntennaGain': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.u8(0);
      return voidCall(c, (s) => _r(self(s)).setAntennaGain(v(s) as int));
    }),
    'PCD_PerformSelfTest': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _r(self(s)).selfTest() ? 1 : 0);
    }),
    'PCD_SoftPowerDown': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _r(self(s)).softPowerDown());
    }),
    'PCD_SoftPowerUp': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _r(self(s)).softPowerUp());
    }),
    'PCD_ReadRegister': NativeFn((c) {
      c.need(1, 4);
      final self = c.selfEv;
      final reg = c.u8(0);
      if (c.n == 1) {
        return Bound(c.t.uchar, (s) => _r(self(s)).readReg(reg(s) as int));
      }
      c.need(3, 4);
      final count = c.u8(1);
      final values = c.raw(2);
      final align = c.intOr(3, 0);
      return voidCall(
        c,
        (s) => _r(self(s)).readRegs(
          reg(s) as int,
          count(s) as int,
          Rc522Buf(values(s) as Ptr),
          align(s) as int,
        ),
      );
    }),
    'PCD_WriteRegister': NativeFn((c) {
      c.need(2, 3);
      final self = c.selfEv;
      final reg = c.u8(0);
      if (c.n == 2) {
        final v = c.u8(1);
        return voidCall(
          c,
          (s) => _r(self(s)).writeReg(reg(s) as int, v(s) as int),
        );
      }
      final count = c.u8(1);
      final values = c.raw(2);
      return voidCall(
        c,
        (s) => _r(
          self(s),
        ).writeRegs(reg(s) as int, count(s) as int, Rc522Buf(values(s) as Ptr)),
      );
    }),
    'PCD_SetRegisterBitMask': _status(2, (r, a) {
      r.setBits(_i(a[0]), _i(a[1]));
      return 0;
    }),
    'PCD_ClearRegisterBitMask': _status(2, (r, a) {
      r.clearBits(_i(a[0]), _i(a[1]));
      return 0;
    }),
    'PCD_CalculateCRC': _status(
      3,
      (r, a) => r.calculateCrc(
        Rc522Buf(a[0] as Ptr),
        _i(a[1]),
        Rc522Buf(a[2] as Ptr),
      ),
    ),
    'PCD_TransceiveData': NativeFn((c) {
      c.need(4, 7);
      final self = c.selfEv;
      final send = c.raw(0), len = c.u8(1), back = c.raw(2), backLen = c.raw(3);
      final valid = c.n > 4 ? c.raw(4) : null;
      final align = c.intOr(5, 0);
      final crc = c.n > 6 ? c.boolean(6) : (_) => 0;
      return Bound(c.t.uchar, (s) {
        final bl = backLen(s);
        final vb = valid?.call(s);
        return _r(self(s)).transceive(
          Rc522Buf(send(s) as Ptr),
          len(s) as int,
          _buf(back(s)),
          bl == null ? null : Rc522Byte(bl as Ptr),
          validBits: vb == null ? null : Rc522Byte(vb as Ptr),
          rxAlign: align(s) as int,
          checkCrc: crc(s) == 1,
        );
      });
    }),
    'PICC_RequestA': _status(
      2,
      (r, a) =>
          r.requestOrWakeup(Rc522.reqa, _buf(a[0]), Rc522Byte(a[1] as Ptr)),
    ),
    'PICC_WakeupA': _status(
      2,
      (r, a) =>
          r.requestOrWakeup(Rc522.wupa, _buf(a[0]), Rc522Byte(a[1] as Ptr)),
    ),
    'PICC_Select': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final uid = c.raw(0);
      final bits = c.intOr(1, 0);
      return Bound(
        c.t.uchar,
        (s) => _r(self(s)).select(nativeArg<Rc522Uid>(uid(s)), bits(s) as int),
      );
    }),
    'PICC_HaltA': _status(0, (r, _) => r.haltA()),
    'PCD_Authenticate': _status(
      4,
      (r, a) => r.authenticate(
        _i(a[0]),
        _i(a[1]),
        nativeArg<Rc522Key>(a[2]),
        nativeArg<Rc522Uid>(a[3]),
      ),
    ),
    'PCD_StopCrypto1': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _r(self(s)).stopCrypto1());
    }),
    'MIFARE_Read': _status(
      3,
      (r, a) => r.mifareRead(_i(a[0]), _buf(a[1]), Rc522Byte(a[2] as Ptr)),
    ),
    'MIFARE_Write': _status(
      3,
      (r, a) => r.mifareWrite(_i(a[0]), _buf(a[1]), _i(a[2])),
    ),
    'MIFARE_Ultralight_Write': _status(
      3,
      (r, a) => r.ultralightWrite(_i(a[0]), _buf(a[1]), _i(a[2])),
    ),
    'MIFARE_Decrement': _status(
      2,
      (r, a) => r.twoStep(Rc522.mfDecrement, _i(a[0]), a[1] as int),
    ),
    'MIFARE_Increment': _status(
      2,
      (r, a) => r.twoStep(Rc522.mfIncrement, _i(a[0]), a[1] as int),
    ),
    'MIFARE_Restore': _status(
      1,
      (r, a) => r.twoStep(Rc522.mfRestore, _i(a[0]), 0),
    ),
    'MIFARE_Transfer': _status(1, (r, a) => r.transfer(_i(a[0]))),
    'MIFARE_GetValue': _status(2, (r, a) => r.getValue(_i(a[0]), a[1] as Ptr)),
    'MIFARE_SetValue': _status(2, (r, a) => r.setValue(_i(a[0]), a[1] as int)),
    'PICC_IsNewCardPresent': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _r(self(s)).isNewCardPresent() ? 1 : 0);
    }),
    'PICC_ReadCardSerial': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _r(self(s)).readCardSerial() ? 1 : 0);
    }),
    'PCD_DumpVersionToSerial': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) {
        final r = _r(self(s));
        SerialPort(r.m, 0).write(r.versionText());
      });
    }),
    'PICC_DumpToSerial': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final uid = c.raw(0);
      return voidCall(
        c,
        (s) => _r(self(s)).dumpToSerial(nativeArg<Rc522Uid>(uid(s))),
      );
    }),
    'PICC_DumpMifareClassicToSerial': NativeFn((c) {
      c.need(3);
      final self = c.selfEv;
      final uid = c.raw(0), type = c.u8(1), key = c.raw(2);
      return voidCall(
        c,
        (s) => _r(self(s)).dumpClassic(
          nativeArg<Rc522Uid>(uid(s)),
          type(s) as int,
          nativeArg<Rc522Key>(key(s)),
        ),
      );
    }),
    'PICC_DumpMifareClassicSectorToSerial': NativeFn((c) {
      c.need(3);
      final self = c.selfEv;
      final uid = c.raw(0), key = c.raw(1), sector = c.u8(2);
      return voidCall(
        c,
        (s) => _r(self(s)).dumpSector(
          nativeArg<Rc522Uid>(uid(s)),
          nativeArg<Rc522Key>(key(s)),
          sector(s) as int,
        ),
      );
    }),
    'PICC_DumpMifareUltralightToSerial': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _r(self(s)).dumpUltralight());
    }),
    'PICC_DumpDetailsToSerial': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final uid = c.raw(0);
      return voidCall(c, (s) {
        final r = _r(self(s));
        SerialPort(r.m, 0).write(r.detailsText(nativeArg<Rc522Uid>(uid(s))));
      });
    }),
  },
);

final mfrc522Library = Library(
  name: 'MFRC522',
  headers: const ['MFRC522.h'],
  classes: [mfrc522Class, _uidClass, _keyClass],
  types: {
    'MFRC522::StatusCode': (t) => t.uchar,
    'MFRC522::PICC_Type': (t) => t.uchar,
    'MFRC522::PCD_Register': (t) => t.uchar,
    'MFRC522::PCD_Command': (t) => t.uchar,
    'MFRC522::PICC_Command': (t) => t.uchar,
    'MFRC522::PCD_RxGain': (t) => t.uchar,
  },
);
