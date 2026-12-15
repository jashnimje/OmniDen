import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

class _Mem implements I2cDevice {
  final regs = List.filled(16, 0);
  int ptr = 0;
  bool first = true;

  @override
  int get i2cAddress => 0x50;
  @override
  bool i2cStart(bool read) {
    first = !read;
    return true;
  }

  @override
  bool i2cWrite(int b) {
    if (first) {
      ptr = b;
      first = false;
    } else {
      regs[ptr++ & 15] = b;
    }
    return true;
  }

  @override
  int i2cRead(bool ack) => regs[ptr++ & 15];
  @override
  void i2cStop() {}
}

class _Spi implements SpiDevice {
  @override
  bool spiSelected = false;
  final seen = <int>[];
  @override
  int spiTransfer(int mosi) {
    seen.add(mosi);
    return mosi ^ 0xff;
  }
}

class _Rom extends OneWireDevice with OneWireBytes {
  final got = <int>[];
  @override
  bool oneWireReset() {
    oneWireClear();
    return true;
  }

  @override
  void oneWireByte(int byte) {
    got.add(byte);
    if (byte == 0x33) oneWireSend([0x28, 0xaa, 0x01]);
  }
}

class _Sink implements UartEndpoint {
  final bytes = <int>[];
  @override
  void uartReceive(int byte) => bytes.add(byte);
}

void main() {
  group('simulated time', () {
    test('fires in time order, same-time events in the order added', () {
      final c = SimClock();
      final seen = <String>[];
      c.at(300, () => seen.add('c'));
      c.at(100, () => seen.add('a'));
      c.at(100, () => seen.add('b'));
      final gone = c.at(200, () => seen.add('x'));
      c.cancel(gone);
      c.advanceTo(250);
      expect(seen, ['a', 'b']);
      expect(c.now, 250);
      c.advanceTo(1000);
      expect(seen, ['a', 'b', 'c']);
    });

    test('an event added by an event runs in the same advance', () {
      final c = SimClock();
      var n = 0;
      void tick() {
        if (++n < 5) c.after(10, tick);
      }

      c.after(10, tick);
      c.advanceTo(1000);
      expect(n, 5);
    });

    test('tells the chip when an earlier event arrives', () {
      final c = SimClock();
      final told = <int>[];
      c.onEarliestChanged = told.add;
      c.at(500, () {});
      c.at(900, () {});
      c.at(200, () {});
      expect(told, [500, 200]);
    });
  });

  group('Intel HEX', () {
    test('reads data and extended address records', () {
      final flash = parseIntelHex(
        ':0400000001020304F2\n:020000021000EC\n:02000000AABB99\n:00000001FF\n',
        size: 0x20000,
      );
      expect(flash.sublist(0, 5), [1, 2, 3, 4, 0xff]);
      expect(flash.sublist(0x10000, 0x10002), [0xaa, 0xbb]);
    });

    test('rejects a bad checksum and a record past the flash', () {
      expect(
        () => parseIntelHex(':0400000001020304F3\n'),
        throwsFormatException,
      );
      expect(
        () => parseIntelHex(':02FFFF00AABB9A\n', size: 0x100),
        throwsFormatException,
      );
    });
  });

  test(
    'I2C: write a pointer and data, read back, nack at an empty address',
    () {
      final bus = I2cBus();
      final mem = _Mem();
      expect(bus.attach(mem), isTrue);
      expect(bus.attach(_Mem()), isFalse);
      expect(bus.start(0x50, read: false), isTrue);
      bus.write(3);
      bus.write(0x11);
      bus.write(0x22);
      bus.stop();
      expect(bus.start(0x50, read: false), isTrue);
      bus.write(3);
      expect(bus.start(0x50, read: true), isTrue);
      expect([bus.read(ack: true), bus.read(ack: false)], [0x11, 0x22]);
      bus.stop();
      expect(bus.start(0x51, read: false), isFalse);
      expect(bus.write(1), isFalse);
      expect(bus.log.map((t) => '$t'), [
        'W 0x50 [03 11 22]',
        'W 0x50 [03]',
        'R 0x50 [11 22]',
        'W 0x51 NACK []',
      ]);
    },
  );

  test('SPI: only the selected device answers', () {
    final bus = SpiBus();
    final dev = _Spi();
    bus.attach(dev);
    expect(bus.transfer(0x12), 0xff);
    dev.spiSelected = true;
    expect(bus.transfer(0x12), 0xed);
    expect(dev.seen, [0x12]);
  });

  test(
    'UART: bytes out to listeners, bytes in queued while the chip is busy',
    () {
      final bus = UartBus();
      final sink = _Sink();
      bus.attach(sink);
      bus.send(0x41);
      expect(sink.bytes, [0x41]);
      var busy = true;
      final took = <int>[];
      bus.toChip = (b) {
        if (busy) return false;
        took.add(b);
        busy = true;
        return true;
      };
      bus.deliver(1);
      bus.deliver(2);
      expect(bus.queued, 2);
      busy = false;
      bus.drain();
      expect(took, [1]);
      busy = false;
      bus.drain();
      expect(took, [1, 2]);
    },
  );

  test('one-wire: reset and presence, a byte written, bytes read back', () {
    final clock = SimClock();
    final net = Network();
    final wire = net.addNet('dq');
    final v5 = net.addNet('5V', rail: Rail.fiveVolt, railVolts: 5);
    net.addElement(Resistor('pullup', wire, v5, 4700));
    final master = net.addDriver(wire, 'board.D2');
    final pull = net.addDriver(wire, 'rom');
    net.build();
    final bus = OneWireBus(clock, wire, pull);
    final rom = _Rom();
    bus.attach(rom);

    void at(int us, void Function() f) => clock.at(us * nsPerUs, f);
    var t = 10;
    bool? presence;
    at(t, () => master.set(0, 25));
    at(t += 500, master.release);
    at(t + 70, () => presence = wire.level == false);
    t += 500;
    void writeBit(int bit) {
      at(t, () => master.set(0, 25));
      at(t + (bit == 1 ? 5 : 65), master.release);
      t += 75;
    }

    final read = <bool?>[];
    void readBit() {
      at(t, () => master.set(0, 25));
      at(t + 2, master.release);
      at(t + 13, () => read.add(wire.level));
      t += 75;
    }

    for (var i = 0; i < 8; i++) {
      writeBit((0x33 >> i) & 1);
    }
    for (var i = 0; i < 24; i++) {
      readBit();
    }
    clock.advanceTo((t + 100) * nsPerUs);
    expect(presence, isTrue);
    expect(rom.got, [0x33]);
    int byteAt(int i) =>
        [for (var b = 0; b < 8; b++) read[i * 8 + b] == true ? 1 << b : 0]
            .fold(0, (a, b) => a | b);
    expect([byteAt(0), byteAt(1), byteAt(2)], [0x28, 0xaa, 0x01]);
    expect(bus.log.first, 'reset');
  });
}
