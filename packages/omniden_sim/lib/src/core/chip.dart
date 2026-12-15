/// The board abstraction a chip model plugs into: the pins, buses and
/// clock of the shared layer, and the calls the runner makes on any chip.
library;

import '../bus/i2c.dart';
import '../bus/spi.dart';
import '../bus/uart.dart';
import 'pins.dart';
import 'time.dart';

/// What the shared layer gives a chip: the board's pins by GPIO number, its
/// buses, and the clock.
class ChipIo {
  ChipIo({
    required this.clock,
    required this.pins,
    required this.i2c,
    required this.spi,
    required this.serial,
  });

  final SimClock clock;
  final Map<int, BoardPin> pins;
  final I2cBus i2c;
  final SpiBus spi;

  /// The chip's first serial port, the one wired to USB.
  final UartBus serial;
}

/// A chip model running a program.
abstract class Chip {
  /// The chip's clock in hertz.
  double get clockHz;

  /// Instructions run since power-on.
  int get instructions;

  /// Runs until the shared clock reaches [time] nanoseconds, firing every
  /// shared event on the way at its own instant.
  void runUntil(int time);

  /// Runs one instruction.
  void step();

  /// Set when the program stopped and cannot go on, with why.
  String? get halted;

  /// The chip's non-volatile memory, kept across resets.
  List<int> get eeprom;
}
