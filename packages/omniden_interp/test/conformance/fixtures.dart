// The outside world each conformance sketch expects: input pins, I2C
// devices, sensor frames and network replies. Shared by the conformance
// test and tool/check_expected.dart.
import 'dart:io';

import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';

/// The folder that holds the sketches and their expected output.
Directory conformanceDir() {
  for (final p in [
    'test/conformance',
    'packages/omniden_interp/test/conformance',
  ]) {
    final d = Directory(p);
    if (d.existsSync()) return d;
  }
  throw StateError('Run from the omniden_interp package folder.');
}

/// Boards a sketch is checked on. Library sketches name the boards their
/// library exists on.
List<Board> boardsFor(String name) => switch (name) {
  'lib_servo' || 'lib_eeprom' => [Board.uno],
  'lib_network' => [Board.esp32],
  _ => [Board.uno, Board.esp32],
};

/// How long a sketch runs, in simulated time.
Duration runTimeFor(String name) => switch (name) {
  'interrupts' => const Duration(milliseconds: 2500),
  'lib_dht' || 'lib_network' => const Duration(seconds: 6),
  'lib_lcd' => const Duration(seconds: 2),
  _ => const Duration(seconds: 1),
};

class _Echo implements FakeI2cDevice {
  final List<int> last = [];
  @override
  bool write(List<int> bytes) {
    last
      ..clear()
      ..addAll(bytes);
    return true;
  }

  @override
  List<int> read(int count) => [
    for (var i = 0; i < count; i++) i < last.length ? last[i] + 1 : 0,
  ];
}

/// A fresh HAL with what [name] needs, for [board].
FakeHal halFor(String name, Board board) {
  final hal = FakeHal(eepromSize: board.eepromSize);
  switch (name) {
    case 'serial_input':
      hal.sendSerial('7x12 45\nhi\n');
    case 'pins_io':
      hal.setInput(4, false);
      hal.analogValues[board.id == 'uno' ? 14 : 36] = 612;
    case 'map_constrain':
      hal.analogValues[board.id == 'uno' ? 14 : 36] = 300;
    case 'interrupts':
      for (var k = 1; k <= 5; k++) {
        hal.setInputAt(k * 100000, 2, true);
        hal.setInputAt(k * 100000 + 10000, 2, false);
      }
      // Edges after detachInterrupt are not counted.
      hal.setInputAt(1500000, 2, true);
      hal.setInputAt(1510000, 2, false);
    case 'pulse_in':
      hal.setInputAt(220, 4, true);
      hal.setInputAt(1380, 4, false);
    case 'lib_wire':
      hal.i2c[0x48] = _Echo();
    case 'lib_lcd':
      hal.i2c[0x27] = FakeLcdBackpack();
    case 'lib_dht':
      hal.dht[7] = [0x02, 0x8C, 0x00, 0xEA, 0x78];
      hal.at(2000000, () => hal.dht[7] = [0x02, 0x8C, 0x80, 0x37, 0x45]);
      hal.at(4500000, () => hal.dht[7] = [0x02, 0x8C, 0x80, 0x37, 0x00]);
    case 'lib_keypad':
      void press(int at, int row, int col) {
        hal.at(at, () => hal.closeSwitch(row, col));
        hal.at(at + 100000, () => hal.openSwitch(row, col));
      }
      press(100000, 9, 5);
      press(300000, 8, 4);
      press(500000, 6, 3);
    case 'lib_network':
      final net = hal.network;
      net.http['GET http://example.test/temp'] = const SimHttpResponse(
        200,
        '21.5',
      );
      hal.at(4000000, () {
        net.deliver('den/led', 'on');
        net.deliver('den/led', 'off');
      });
  }
  return hal;
}

/// Runs a sketch and returns its serial output with `\n` line ends.
(String, FakeHal, SketchRun) runConformance(
  String name,
  String source,
  Board board,
) {
  final hal = halFor(name, board);
  final run = Sketch.compile(source, board: board).start(hal);
  run.runFor(runTimeFor(name));
  var out = hal.serialText;
  if (run.error != null) out += 'ERROR: ${run.error}\n';
  return (out, hal, run);
}
