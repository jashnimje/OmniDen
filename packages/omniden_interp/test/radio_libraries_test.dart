import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

/// The IR, 433 MHz, RFID and radar library models against the in-memory
/// board: what they put on the pins and what they read back from them.
void main() {
  /// The carrier the sender switched, as mark and space times from its
  /// tone log on [pin].
  List<int> irTimes(FakeHal hal, int pin) {
    final out = <int>[];
    int? on, last;
    for (final (t, p, f) in hal.tones) {
      if (p != pin) continue;
      if (f > 0 && on == null) {
        if (last != null) out.add(t - last);
        on = t;
      } else if (f == 0 && on != null) {
        out.add(t - on);
        last = t;
        on = null;
      }
    }
    return out;
  }

  /// Plays [times] (mark first) into [pin] as a receiver's output, which
  /// is low during a mark, starting at [at] microseconds.
  int playIr(FakeHal hal, int pin, List<int> times, int at) {
    var t = at;
    for (var i = 0; i < times.length; i++) {
      hal.setInputAt(t, pin, i.isOdd);
      t += times[i];
    }
    hal.setInputAt(t, pin, true);
    return t;
  }

  group('IRremote', () {
    const receive = '''
#include <IRremote.hpp>
void setup() { Serial.begin(115200); IrReceiver.begin(15, DISABLE_LED_FEEDBACK); }
void loop() {
  if (IrReceiver.decode()) {
    Serial.print(getProtocolString(IrReceiver.decodedIRData.protocol));
    Serial.print(' ');
    Serial.print(IrReceiver.decodedIRData.address, HEX);
    Serial.print(' ');
    Serial.print(IrReceiver.decodedIRData.command, HEX);
    Serial.print(' ');
    Serial.print(IrReceiver.decodedIRData.decodedRawData, HEX);
    Serial.print(' ');
    Serial.println(IrReceiver.decodedIRData.flags & IRDATA_FLAGS_IS_REPEAT ? 1 : 0);
    IrReceiver.resume();
  }
}
''';

    test('decodes NEC, RC5 and Sony frames into protocol, address and '
        'command', () {
      final hal = FakeHal()..setInput(15, true);
      final run = Sketch.compile(receive, board: Board.picoW).start(hal);
      var t = 10000;
      t = playIr(hal, 15, IrEncode.nec(IrEncode.necData(0x00, 0x45)), t);
      t = playIr(
        hal,
        15,
        IrEncode.rc5(IrEncode.rc5Data(0x05, 0x21)),
        t + 200000,
      );
      playIr(hal, 15, IrEncode.sony(0x1 << 7 | 0x15, 12), t + 200000);
      run.runFor(const Duration(seconds: 1));
      expect(run.error, isNull, reason: run.error?.describe);
      expect(hal.serialText.trim().split('\n'), [
        'NEC 0 45 BA45FF00 0',
        'RC5 5 21 1161 0',
        'Sony 1 15 95 0',
      ]);
    });

    test('a held button sends repeat frames, flagged as repeats with the '
        'last code', () {
      final hal = FakeHal()..setInput(15, true);
      final run = Sketch.compile(receive, board: Board.picoW).start(hal);
      final t = playIr(
        hal,
        15,
        IrEncode.nec(IrEncode.necData(0x04, 0x08)),
        10000,
      );
      playIr(hal, 15, IrEncode.necRepeat, t + 40000);
      run.runFor(const Duration(milliseconds: 500));
      expect(hal.serialText.trim().split('\n'), [
        'NEC 4 8 F708FB04 0',
        'NEC 4 8 0 1',
      ]);
    });

    test('noise too short for any frame is dropped, an unknown frame gets '
        'the hash', () {
      final hal = FakeHal()..setInput(15, true);
      final run = Sketch.compile(receive, board: Board.picoW).start(hal);
      final t = playIr(hal, 15, const [300], 10000);
      playIr(hal, 15, const [
        3000,
        1000,
        3000,
        1000,
        3000,
        1000,
        3000,
      ], t + 50000);
      run.runFor(const Duration(milliseconds: 300));
      expect(hal.serialText.trim().split('\n'), [
        'UNKNOWN 0 0 ${IrDecode.hash(const [3000, 1000, 3000, 1000, 3000, 1000, 3000]).toRadixString(16).toUpperCase()} 0',
      ]);
    });

    test('IrSender switches the carrier for a frame that decodes back', () {
      final hal = FakeHal();
      final run = Sketch.compile('''
#include <IRremote.hpp>
void setup() {
  IrSender.begin(15);
  IrSender.sendNEC(0x00, 0x45, 0);
  IrSender.sendSony(0x01, 0x15, 0, 12);
}
void loop() {}
''', board: Board.picoW).start(hal);
      run.runFor(const Duration(milliseconds: 500));
      expect(run.error, isNull, reason: run.error?.describe);
      expect(hal.tones.where((t) => t.$3 > 0).map((t) => t.$3).toSet(), {
        38000,
        40000,
      });
      final times = irTimes(hal, 15);
      final nec = IrDecode.frame(times.sublist(0, 67))!;
      expect(nec.protocol, IrProtocol.nec);
      expect(nec.fields, (0x00, 0x45));
      final sony = IrDecode.frame(times.sublist(68))!;
      expect(sony.protocol, IrProtocol.sony);
      expect(sony.fields, (0x01, 0x15));
    });

    test('printIRResultShort prints the library line', () {
      final hal = FakeHal()..setInput(2, true);
      final run = Sketch.compile('''
#include <IRremote.hpp>
void setup() { Serial.begin(9600); IrReceiver.begin(2); }
void loop() {
  if (IrReceiver.decode()) { IrReceiver.printIRResultShort(&Serial); IrReceiver.resume(); }
}
''', board: Board.esp32).start(hal);
      playIr(hal, 2, IrEncode.nec(IrEncode.necData(0x04, 0x08)), 5000);
      run.runFor(const Duration(milliseconds: 200));
      expect(
        hal.serialText.trim(),
        'Protocol=NEC Address=0x4 Command=0x8 Raw-Data=0xF708FB04 32 bits LSB first',
      );
    });
  });

  group('IRremoteESP8266', () {
    test('encodeNEC builds the MSB-first frame and sendNEC sends it', () {
      final hal = FakeHal();
      final run = Sketch.compile('''
#include <IRremoteESP8266.h>
#include <IRsend.h>
IRsend irsend(27);
void setup() {
  Serial.begin(115200);
  irsend.begin();
  uint32_t data = irsend.encodeNEC(0x00, 0x45);
  Serial.println(data, HEX);
  Serial.println(irsend.encodeSony(12, 0x15, 0x01), HEX);
  Serial.println(irsend.encodeRC5(0x05, 0x21), HEX);
  irsend.sendNEC(data);
}
void loop() {}
''', board: Board.esp32).start(hal);
      run.runFor(const Duration(milliseconds: 300));
      expect(run.error, isNull, reason: run.error?.describe);
      expect(hal.serialText.trim().split('\n'), ['FFA25D', 'A90', '161']);
      final nec = IrDecode.frame(irTimes(hal, 27))!;
      expect(nec.fields, (0x00, 0x45));
    });

    test('decode fills decode_results the library way', () {
      final hal = FakeHal()..setInput(14, true);
      final run = Sketch.compile('''
#include <IRremoteESP8266.h>
#include <IRrecv.h>
#include <IRutils.h>
IRrecv irrecv(14);
decode_results results;
void setup() { Serial.begin(115200); irrecv.enableIRIn(); }
void loop() {
  if (irrecv.decode(&results)) {
    Serial.print(typeToString(results.decode_type, results.repeat));
    Serial.print(' ');
    Serial.print(results.address, HEX);
    Serial.print(' ');
    Serial.print(results.command, HEX);
    Serial.print(' ');
    Serial.print(uint64ToString(results.value, 16));
    Serial.print(' ');
    Serial.println(results.bits);
    irrecv.resume();
  }
}
''', board: Board.esp8266).start(hal);
      var t = playIr(
        hal,
        14,
        IrEncode.nec(IrEncode.necData(0x00, 0x45)),
        10000,
      );
      t = playIr(hal, 14, IrEncode.necRepeat, t + 40000);
      t = playIr(
        hal,
        14,
        IrEncode.rc5(IrEncode.rc5Data(0x05, 0x21)),
        t + 100000,
      );
      playIr(hal, 14, IrEncode.sony(0x01 << 7 | 0x15, 12), t + 100000);
      run.runFor(const Duration(seconds: 1));
      expect(run.error, isNull, reason: run.error?.describe);
      expect(hal.serialText.trim().split('\n'), [
        'NEC 0 45 FFA25D 32',
        'NEC (Repeat) 0 0 FFFFFFFFFFFFFFFF 0',
        'RC5 5 21 161 12',
        'SONY 1 15 A90 12',
      ]);
    });
  });

  group('RCSwitch', () {
    test('send drives the protocol 1 pulses, ten times by default', () {
      final hal = FakeHal();
      final run = Sketch.compile('''
#include <RCSwitch.h>
RCSwitch radio;
void setup() { radio.enableTransmit(4); radio.send(5393, 24); }
void loop() {}
''').start(hal);
      run.runFor(const Duration(seconds: 1));
      expect(run.error, isNull, reason: run.error?.describe);
      final edges = hal.writes.where((w) => w.$2 == 4).toList();
      // Each repeat is 24 bits and a sync, two levels each, then the low
      // the send ends on.
      expect(edges.length, 10 * 25 * 2 + 1);
      final d = RcDecoder();
      RcReceived? got;
      for (var i = 1; i < edges.length; i++) {
        got ??= d.edge(edges[i].$1 - edges[i - 1].$1);
      }
      expect('$got', '5393/24 bits/protocol 1');
    });

    test('receive decodes a code heard twice, and the tri-state socket '
        'codes come out as the library builds them', () {
      final hal = FakeHal()..setInput(2, false);
      final run = Sketch.compile('''
#include <RCSwitch.h>
RCSwitch radio;
void setup() { Serial.begin(9600); radio.enableReceive(0); }
void loop() {
  if (radio.available()) {
    Serial.print(radio.getReceivedValue());
    Serial.print(' ');
    Serial.print(radio.getReceivedBitlength());
    Serial.print(' ');
    Serial.print(radio.getReceivedProtocol());
    Serial.print(' ');
    Serial.println(radio.getReceivedDelay());
    radio.resetAvailable();
  }
}
''').start(hal);
      var t = 5000;
      final pulses = rcPulses(1361, 24, rcProtocols[0]);
      for (var r = 0; r < 3; r++) {
        for (final (high, us) in pulses) {
          hal.setInputAt(t, 2, high);
          t += us;
        }
      }
      run.runFor(const Duration(milliseconds: 300));
      expect(run.error, isNull, reason: run.error?.describe);
      expect(hal.serialText.trim().split('\n').first, '1361 24 1 350');
    });
  });

  group('MFRC522', () {
    test('register reads and writes go over SPI with the select line low', () {
      final hal = FakeHal();
      final seen = <int>[];
      hal.spi = (b) {
        seen.add(b);
        return seen.length.isEven ? 0x92 : 0;
      };
      final run = Sketch.compile('''
#include <SPI.h>
#include <MFRC522.h>
MFRC522 reader(10, 9);
void setup() {
  Serial.begin(9600);
  SPI.begin();
  reader.PCD_WriteRegister(MFRC522::TModeReg, 0x80);
  Serial.println(reader.PCD_ReadRegister(MFRC522::VersionReg), HEX);
  Serial.println(MFRC522::GetStatusCodeName(MFRC522::STATUS_TIMEOUT));
  Serial.println(reader.PICC_GetTypeName(reader.PICC_GetType(0x08)));
  MFRC522::MIFARE_Key key;
  for (byte i = 0; i < 6; i++) key.keyByte[i] = 0xFF;
  Serial.println(key.keyByte[5]);
}
void loop() {}
''').start(hal);
      run.runFor(const Duration(milliseconds: 20));
      expect(run.error, isNull, reason: run.error?.describe);
      expect(seen.sublist(0, 4), [0x2A << 1 & 0x7E, 0x80, 0x80 | 0x37 << 1, 0]);
      expect(hal.serialText.trim().split('\n'), [
        '92',
        'Timeout in communication.',
        'MIFARE 1KB',
        '255',
      ]);
      // The select line was driven low for each access and left high.
      expect(hal.writes.where((w) => w.$2 == 10).map((w) => w.$3).take(4), [
        false,
        true,
        false,
        true,
      ]);
    });

    test('with no reader on the bus, a card is never present', () {
      final hal = FakeHal();
      final run = Sketch.compile('''
#include <SPI.h>
#include <MFRC522.h>
MFRC522 reader(10, 9);
void setup() { Serial.begin(9600); SPI.begin(); reader.PCD_Init(); }
void loop() {
  Serial.println(reader.PICC_IsNewCardPresent() ? "card" : "none");
  delay(100);
}
''').start(hal);
      run.runFor(const Duration(milliseconds: 400));
      expect(run.error, isNull, reason: run.error?.describe);
      expect(hal.serialText, contains('none'));
      expect(hal.serialText, isNot(contains('card')));
    });
  });

  group('ld2410', () {
    List<int> dataFrame(int state, int moving, int energy, int still) => [
      0xF4, 0xF3, 0xF2, 0xF1, 0x0D, 0x00, 0x02, 0xAA, state, //
      moving & 0xFF, moving >> 8, energy, still & 0xFF, still >> 8, 40,
      0x50, 0x00, 0x55, 0x00, 0xF8, 0xF7, 0xF6, 0xF5,
    ];

    test('read() parses the radar data frames on the stream', () {
      final hal = FakeHal();
      final run = Sketch.compile('''
#include <ld2410.h>
ld2410 radar;
void setup() { Serial.begin(256000); radar.begin(Serial, false); }
void loop() {
  if (radar.read() && radar.presenceDetected()) {
    Serial.print(radar.movingTargetDetected() ? radar.movingTargetDistance() : 0);
    Serial.print(",");
    Serial.print(radar.movingTargetEnergy());
    Serial.print(",");
    Serial.println(radar.stationaryTargetDistance());
    delay(1000);
  }
}
''', board: Board.esp32).start(hal);
      run.runFor(const Duration(milliseconds: 10));
      // Noise before the frame is skipped.
      hal.sendSerial(
        String.fromCharCodes([0x00, 0xF4, 0x12, ...dataFrame(3, 150, 77, 90)]),
      );
      run.runFor(const Duration(milliseconds: 20));
      expect(run.error, isNull, reason: run.error?.describe);
      expect(hal.serialText, contains('150,77,90'));
    });

    test('begin() waits for the firmware version and gives up when the '
        'radar never answers', () {
      final hal = FakeHal();
      final run = Sketch.compile('''
#include <ld2410.h>
ld2410 radar;
void setup() {
  Serial.begin(256000);
  unsigned long t = millis();
  bool ok = radar.begin(Serial);
  Serial.println(ok ? "found" : "none");
  Serial.println(millis() - t >= 1000 ? "waited" : "quick");
}
void loop() {}
''', board: Board.esp32).start(hal);
      run.runFor(const Duration(seconds: 3));
      expect(run.error, isNull, reason: run.error?.describe);
      // It sent the enter-configuration command frame.
      expect(hal.serialRaw.codeUnits.take(10), [
        0xFD,
        0xFC,
        0xFB,
        0xFA,
        0x04,
        0x00,
        0xFF,
        0x00,
        0x01,
        0x00,
      ]);
      expect(hal.serialText, contains('none'));
      expect(hal.serialText, contains('waited'));
    });
  });

  test('SPISettings reach the board: clock, bit order and mode', () {
    final hal = FakeHal();
    final run = Sketch.compile('''
#include <SPI.h>
void setup() {
  SPI.begin();
  SPI.beginTransaction(SPISettings(2000000, LSBFIRST, SPI_MODE3));
  SPI.transfer(0x5A);
  SPI.endTransaction();
}
void loop() {}
''', board: Board.esp32).start(hal);
    run.runFor(const Duration(milliseconds: 5));
    expect(run.error, isNull, reason: run.error?.describe);
    expect(hal.spiClock, (2000000, false, 3));
    final uno = FakeHal();
    Sketch.compile('''
#include <SPI.h>
void setup() { SPI.begin(); SPI.setClockDivider(SPI_CLOCK_DIV16); SPI.setDataMode(SPI_MODE1); }
void loop() {}
''').start(uno).runFor(const Duration(milliseconds: 5));
    expect(uno.spiClock, (1000000, true, 1));
  });

  test('autoReadTask is only in the ESP32 build of ld2410', () {
    const src = '''
#include <ld2410.h>
ld2410 radar;
void setup() { radar.autoReadTask(); }
void loop() {}
''';
    expect(Sketch.compile(src, board: Board.esp32), isNotNull);
    expect(
      () => Sketch.compile(src, board: Board.picoW),
      throwsA(
        isA<SketchError>().having(
          (e) => e.message,
          'message',
          contains('only in the ESP32 build'),
        ),
      ),
    );
  });

  test('BTstackLib advertises an iBeacon on the Pico W', () {
    final hal = FakeHal();
    final run = Sketch.compile('''
#include <BTstackLib.h>
UUID id("8F3B6A2E-5C1D-4E7A-9B0F-2D4C6E8A1B3C");
void setup() {
  BTstack.setup("beacon");
  BTstack.iBeaconConfigure(&id, 1, 2, (uint8_t)-59);
  BTstack.startAdvertising();
}
void loop() { BTstack.loop(); }
''', board: Board.picoW).start(hal);
    run.runFor(const Duration(milliseconds: 20));
    expect(run.error, isNull, reason: run.error?.describe);
    final ad = hal.network.ble.advert!;
    expect(ad.name, 'beacon');
    expect(ad.manufacturerData!.sublist(0, 5), [0x4C, 0x00, 0x02, 0x15, 0x8F]);
    expect(ad.manufacturerData!.sublist(20), [0, 1, 0, 2, 0xC5]);
  });
}
