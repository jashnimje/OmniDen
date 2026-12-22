import 'dart:io';

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

/// The IR, 433 MHz, RFID and radar parts on the bench: the samples' own
/// circuits, with their compiled programs on the Uno's chip model and their
/// source on the interpreter, talking to the parts over the air, over SPI
/// and over a serial port.
void main() {
  const samples = '../omniden_app/assets/samples';
  if (!Directory(samples).existsSync()) {
    test(
      'samples',
      () {},
      skip: 'the app samples are not next to this package',
    );
    return;
  }
  String read(String path) => File('$samples/$path').readAsStringSync();

  /// The sample's circuit moved onto [board], with [pins] mapping the
  /// Uno's GPIOs to the board's.
  Simulation interpreted(String id, String board, Map<int, int> pins) {
    final own = File('$samples/$id/circuit.$board.yaml');
    final drawn = loadCircuit(
      own.existsSync() ? own.readAsStringSync() : read('$id/circuit.yaml'),
    ).orThrow;
    final c = drawn.board == board
        ? drawn
        : retargetCircuit(drawn, board, pins)!;
    return Simulation(c, sketch: read('$id/$id.ino'));
  }

  Simulation uno(String id) => Simulation(
    loadCircuit(read('$id/circuit.yaml')).orThrow,
    hex: read('$id/uno.hex'),
  );

  void run(Simulation sim, int ms) => sim.runFor(Duration(milliseconds: ms));

  group('IR', () {
    test('a remote key reaches the compiled IRremote on the Uno', () async {
      final sim = uno('ir_receive');
      run(sim, 300);
      sim.control('remote', 'ch_minus', true);
      run(sim, 150);
      sim.control('remote', 'ch_minus', false);
      run(sim, 300);
      expect(sim.serialText, contains('Received NEC address 0x0 command 0x45'));
      expect(sim.partState('rx')['last_code'], 'NEC address 0x0 command 0x45');
      await sim.dispose();
    });

    for (final (board, pin) in [
      ('esp32', 27),
      ('esp8266', 14),
      ('pico_w', 15),
    ]) {
      test('a remote key reaches the sample on the $board', () async {
        final sim = interpreted('ir_receive', board, {2: pin});
        run(sim, 300);
        sim.control('remote', 'vol_plus', true);
        run(sim, 80);
        sim.control('remote', 'vol_plus', false);
        run(sim, 300);
        expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
        expect(
          sim.serialText,
          contains('Received NEC address 0x0 command 0x15'),
        );
        await sim.dispose();
      });
    }

    test('an RC5 and a Sony remote decode too', () async {
      for (final (protocol, name) in [('rc5', 'RC5'), ('sony', 'SONY')]) {
        final yaml = read('ir_receive/circuit.yaml').replaceFirst(
          'kind: ir_remote, label: Remote}',
          'kind: ir_remote, label: Remote, props: {protocol: $protocol, address: 5}}',
        );
        final moved = retargetCircuit(loadCircuit(yaml).orThrow, 'esp32', {
          2: 27,
        })!;
        final sim = Simulation(
          moved,
          sketch: read('ir_receive/ir_receive.ino'),
        );
        expect(sim.part<IrRemoteModel>('remote').protocol.name, protocol);
        run(sim, 300);
        sim.control('remote', '1', true);
        run(sim, 30);
        sim.control('remote', '1', false);
        run(sim, 300);
        expect(
          sim.serialText,
          contains('Received $name address 0x5 command 0xC'),
        );
        await sim.dispose();
      }
    });

    test('the code the compiled sender flashes reaches the receiver beside '
        'it', () async {
      final sim = uno('ir_send');
      run(sim, 600);
      expect(sim.serialText, contains('Sent NEC address 0x0 command 0x45'));
      expect(sim.partState('ir')['flashes'], greaterThan(30));
      expect(
        sim.partState('check')['last_code'],
        'NEC address 0x0 command 0x45',
      );
      await sim.dispose();
    });

    for (final (board, pin) in [
      ('esp32', 27),
      ('esp8266', 14),
      ('pico_w', 15),
    ]) {
      test(
        'the code the sender sends on the $board reaches the receiver',
        () async {
          final sim = interpreted('ir_send', board, {3: pin});
          run(sim, 600);
          expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
          expect(
            sim.partState('check')['last_code'],
            'NEC address 0x0 command 0x45',
          );
          await sim.dispose();
        },
      );
    }
  });

  group('433 MHz', () {
    test('the compiled sketch switches the socket on, and its handset code '
        'reaches the board', () async {
      final sim = uno('rf433');
      run(sim, 1000);
      expect(sim.serialText, isNot(contains('Sent code')));
      run(sim, 5000);
      expect(sim.serialText, contains('Sent code 5393'));
      expect(sim.partState('socket')['on'], isTrue);
      sim.control('socket', 'press_off', true);
      sim.control('socket', 'press_off', false);
      run(sim, 600);
      expect(sim.partState('socket')['on'], isFalse);
      expect(sim.serialText, contains('code: 5396 bits: 24 protocol: 1'));
      await sim.dispose();
    });

    for (final (board, pins) in [
      ('esp32', {4: 27, 2: 26}),
      ('esp8266', {4: 12, 2: 14}),
      ('pico_w', {4: 14, 2: 15}),
    ]) {
      test('RCSwitch on the $board switches the socket and hears the '
          'handset', () async {
        final sim = interpreted('rf433', board, pins);
        run(sim, 6000);
        expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
        expect(sim.partState('socket')['on'], isTrue);
        sim.control('socket', 'press_off', true);
        run(sim, 600);
        expect(sim.partState('socket')['on'], isFalse);
        expect(sim.serialText, contains('code: 5396 bits: 24 protocol: 1'));
        await sim.dispose();
      });
    }
  });

  group('RFID', () {
    test('the compiled MFRC522 library finds the reader and reads a tapped '
        'card', () async {
      final sim = uno('nfc_rc522');
      run(sim, 400);
      expect(sim.serialText, contains('Reader version 0x92'));
      expect(sim.serialText, isNot(contains('Card UID')));
      sim.control('card', 'tapped', true);
      run(sim, 400);
      expect(sim.serialText, contains('Card UID: DE AD BE EF'));
      // Halted, it is read once while it stays put.
      expect('Card UID'.allMatches(sim.serialText).length, 1);
      await sim.dispose();
    });

    for (final (board, pins) in [
      ('esp32', {10: 4, 13: 18, 11: 23, 12: 19, 9: 27}),
      ('esp8266', {10: 4, 13: 14, 11: 13, 12: 12, 9: 5}),
      ('pico_w', {10: 17, 13: 18, 11: 19, 12: 16, 9: 22}),
    ]) {
      test('the MFRC522 model on the $board reads a tapped card', () async {
        final sim = interpreted('nfc_rc522', board, pins);
        run(sim, 400);
        expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
        expect(sim.serialText, contains('Reader version 0x92'));
        sim.control('card', 'tapped', true);
        run(sim, 400);
        expect(sim.serialText, contains('Card UID: DE AD BE EF'));
        await sim.dispose();
      });
    }

    test('key A opens a sector to read and write a block, and a wrong key '
        'times out', () async {
      final c = retargetCircuit(
        loadCircuit(read('nfc_rc522/circuit.yaml')).orThrow,
        'esp32',
        {10: 4, 13: 18, 11: 23, 12: 19, 9: 27},
      )!;
      final sim = Simulation(
        c,
        sketch: '''
#include <SPI.h>
#include <MFRC522.h>
MFRC522 reader(4, 27);
MFRC522::MIFARE_Key key;
void setup() {
  Serial.begin(115200);
  SPI.begin(18, 19, 23, 4);
  reader.PCD_Init();
}
void loop() {
  if (!reader.PICC_IsNewCardPresent() || !reader.PICC_ReadCardSerial()) { delay(50); return; }
  Serial.println(reader.PICC_GetTypeName(reader.PICC_GetType(reader.uid.sak)));
  for (byte i = 0; i < 6; i++) key.keyByte[i] = 0xFF;
  MFRC522::StatusCode s = reader.PCD_Authenticate(MFRC522::PICC_CMD_MF_AUTH_KEY_A, 4, &key, &(reader.uid));
  Serial.println(reader.GetStatusCodeName(s));
  byte data[16] = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16};
  Serial.println(reader.GetStatusCodeName(reader.MIFARE_Write(4, data, 16)));
  byte buffer[18];
  byte size = sizeof(buffer);
  Serial.println(reader.GetStatusCodeName(reader.MIFARE_Read(4, buffer, &size)));
  Serial.print(size); Serial.print(" "); Serial.println(buffer[15]);
  Serial.println(reader.GetStatusCodeName(reader.MIFARE_Read(8, buffer, &size)));
  reader.PICC_HaltA();
  reader.PCD_StopCrypto1();
  reader.PICC_WakeupA(buffer, &size);
  reader.PICC_Select(&(reader.uid));
  key.keyByte[0] = 0x00;
  s = reader.PCD_Authenticate(MFRC522::PICC_CMD_MF_AUTH_KEY_A, 4, &key, &(reader.uid));
  Serial.println(reader.GetStatusCodeName(s));
  Serial.println("done");
  while (true) delay(1000);
}
''',
      );
      run(sim, 300);
      sim.control('card', 'tapped', true);
      run(sim, 800);
      expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
      expect(sim.serialText.trim().split('\n').map((l) => l.trim()), [
        'MIFARE 1KB',
        'Success.',
        'Success.',
        'Success.',
        '18 16',
        'A MIFARE PICC responded with NAK.',
        'Timeout in communication.',
        'done',
      ]);
      expect(sim.part<RfidCardModel>('card').blocks[4], [
        1,
        2,
        3,
        4,
        5,
        6,
        7,
        8,
        9,
        10,
        11,
        12,
        13,
        14,
        15,
        16,
      ]);
      await sim.dispose();
    });
  });

  group('library dumps and tasks', () {
    test('PICC_DumpToSerial prints the card the library way: details, then '
        'every sector with its access bits', () async {
      final c = retargetCircuit(
        loadCircuit(read('nfc_rc522/circuit.yaml')).orThrow,
        'esp32',
        {10: 4, 13: 18, 11: 23, 12: 19, 9: 27},
      )!;
      final sim = Simulation(
        c,
        sketch: '''
#include <SPI.h>
#include <MFRC522.h>
MFRC522 reader(4, 27);
void setup() { Serial.begin(115200); SPI.begin(); reader.PCD_Init(); }
void loop() {
  if (!reader.PICC_IsNewCardPresent() || !reader.PICC_ReadCardSerial()) { delay(50); return; }
  reader.PICC_DumpToSerial(&(reader.uid));
  Serial.println("done");
  while (true) delay(1000);
}
''',
      );
      run(sim, 300);
      sim.control('card', 'tapped', true);
      run(sim, 3000);
      expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
      final text = sim.serialText;
      expect(
        text,
        contains(
          'Card UID: DE AD BE EF\r\nCard SAK: 08\r\nPICC type: MIFARE 1KB\r\n',
        ),
      );
      expect(
        text,
        contains(
          'Sector Block   0  1  2  3   4  5  6  7   8  9 10 11  12 13 14 15  AccessBits\r\n',
        ),
      );
      expect(
        text,
        contains(
          '  15     63   00 00 00 00  00 00 FF 07  80 69 FF FF  FF FF FF FF  [ 0 0 1 ] \r\n',
        ),
      );
      expect(text, contains('          0   DE AD BE EF  22 08 04 00'));
      // Sixteen sectors of four blocks, and the blank line after them.
      expect(RegExp(r'\[ 0 0 [01] \] \r\n').allMatches(text).length, 64);
      expect(text, contains('\r\n\r\ndone'));
      expect(sim.part<RfidCardModel>('card').reads, 64);
      await sim.dispose();
    });

    test('autoReadTask reads the radar beside the sketch, and commands wait '
        'for the task to see their acknowledgement', () async {
      final drawn = loadCircuit(read('ld2410_presence/circuit.esp32.yaml'))
          .orThrow;
      final sim = Simulation(
        drawn,
        sketch: '''
#include <ld2410.h>
ld2410 radar;
void setup() {
  Serial.begin(115200);
  Serial2.begin(256000, SERIAL_8N1, 16, 17);
  Serial.println(radar.begin(Serial2) ? "found" : "none");
  Serial.println(radar.autoReadTask() ? "task" : "no task");
  Serial.println(radar.isAutoReadTaskRunning());
  Serial.println(radar.requestFirmwareVersion() ? "fw" : "no fw");
  Serial.println(radar.firmware_major_version);
}
void loop() {
  delay(500);
  Serial.print("seen ");
  Serial.println(radar.presenceDetected() ? radar.stationaryTargetDistance() : 0);
}
''',
      );
      run(sim, 1500);
      sim.control('radar', 'distance', 180);
      sim.control('radar', 'person', true);
      run(sim, 1200);
      expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
      final lines = sim.serialText.split('\r\n');
      expect(lines.take(5), ['found', 'task', '1', 'fw', '1']);
      expect(sim.serialText, contains('seen 0'));
      expect(sim.serialText, contains('seen 180'));
      await sim.dispose();
    });
  });

  group('LD2410', () {
    for (final (board, pin) in [('esp32', 27), ('pico_w', 15)]) {
      test('the ld2410 model on the $board finds the radar and reads a '
          'person walking', () async {
        final sim = interpreted('ld2410_presence', board, const {});
        expect(sim.circuit.board, board);
        run(sim, 1500);
        expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
        expect(sim.serialText, contains('LD2410 found on the serial port'));
        expect(sim.serialText, contains('presence: 0 moving: 0 still: 0'));
        sim.control('radar', 'distance', 210);
        sim.control('radar', 'person', true);
        run(sim, 1200);
        expect(sim.serialText, contains('presence: 1 moving: 210 still: 210'));
        sim.control('radar', 'walking', false);
        run(sim, 1200);
        expect(sim.serialText, contains('presence: 1 moving: 0 still: 210'));
        expect(sim.wiring.pins[pin]!.level, isTrue);
        await sim.dispose();
      });
    }

    test(
      'OUT alone on the Uno and the ESP8266, held for the no-one time',
      () async {
        for (final sim in [
          uno('ld2410_presence'),
          interpreted('ld2410_presence', 'esp8266', {2: 14}),
        ]) {
          run(sim, 600);
          expect(sim.serialText, contains('presence: 0'));
          sim.control('radar', 'person', true);
          run(sim, 1100);
          expect(sim.serialText, contains('presence: 1'));
          sim.control('radar', 'person', false);
          run(sim, 2000);
          expect(sim.partState('radar')['out'], isTrue);
          run(sim, 4000);
          expect(sim.partState('radar')['out'], isFalse);
          await sim.dispose();
        }
      },
    );
  });

  group('Wi-Fi samples', () {
    Simulation wifi(String id, String board, [Map<int, int> pins = const {}]) =>
        interpreted(id, board, pins);

    test(
      'the OTA sample takes the update the network sends, then restarts',
      () async {
        final sim = wifi('ota_update', 'esp32');
        run(sim, 12000);
        expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
        final text = sim.serialText;
        expect(
          text,
          contains('Ready for updates as omniden-ota at 192.168.1.100'),
        );
        expect(text, contains('Update starting'));
        expect(text, contains('progress: 100'));
        expect(text, contains('Update done, restarting'));
        expect('Ready for updates'.allMatches(text).length, 2);
        expect(sim.network.otaEvents.last, 'end');
        await sim.dispose();
      },
    );

    test('a wrong update password is refused', () async {
      final c = loadCircuit(read('ota_update/circuit.yaml')).orThrow;
      final json = c.toJsonString().replaceFirst('change-me-123', 'not-it');
      final sim = Simulation(
        loadCircuit(json).orThrow,
        sketch: read('ota_update/ota_update.ino'),
      );
      run(sim, 10000);
      expect(sim.serialText, contains('Update failed, error 0'));
      expect(sim.serialText, isNot(contains('Update starting')));
      await sim.dispose();
    });

    test(
      'MQTT joins the test network and broker and switches its LED',
      () async {
        for (final (board, pin) in [
          ('esp32', 27),
          ('esp8266', 14),
          ('pico_w', 15),
        ]) {
          final sim = wifi('mqtt', board, {27: pin});
          run(sim, 3000);
          expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
          expect(sim.serialText, contains('Joined the broker'));
          sim.networkAction('publish', {
            'topic': 'omniden/sample/led/set',
            'payload': 'on',
          });
          run(sim, 200);
          expect(sim.serialText, contains('led: 1'));
          expect(sim.wiring.pins[pin]!.level, isTrue, reason: board);
          await sim.dispose();
        }
      },
    );

    test('the web server answers the browser on the test network', () async {
      for (final board in ['esp32', 'esp8266', 'pico_w']) {
        final sim = wifi('http_server', board);
        run(sim, 3000);
        expect(sim.serialText, contains('Open http://192.168.1.100/'));
        sim.networkAction('fetch', {'url': 'http://192.168.1.100/api/status'});
        run(sim, 300);
        final pages = sim.network.browser.history;
        expect(pages.last.status, 200, reason: board);
        expect(pages.last.responseBody, contains('"uptime_s":'));
        await sim.dispose();
      }
    });

    test('the Wi-Fi setup sample joins the remembered test network', () async {
      for (final board in ['esp32', 'esp8266', 'pico_w']) {
        final sim = wifi('wifi_portal', board);
        run(sim, 7000);
        expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
        expect(
          sim.serialText,
          contains('Joined your-network-name, address 192.168.1.100'),
          reason: board,
        );
        expect(sim.serialText, contains('rssi: -52'));
        await sim.dispose();
      }
    });

    test('the beacon advertises on the ESP32 and the Pico W', () async {
      for (final board in ['esp32', 'pico_w']) {
        final sim = wifi('ble_beacon', board);
        run(sim, 500);
        expect(sim.sketchError, isNull, reason: sim.sketchError?.describe);
        expect(sim.network.ble.advert, isNotNull, reason: board);
        await sim.dispose();
      }
    });
  });
}
