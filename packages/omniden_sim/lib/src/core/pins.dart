/// A board's GPIO pins as the chip model sees them: it sets a drive state,
/// and reads back the level of the net the pin is wired to.
library;

import '../boards/boards.dart';
import '../electrical/network.dart';

export '../electrical/network.dart' show Drive;

/// One level change or drive change on a board pin, for the logic view.
class PinChange {
  const PinChange(this.time, this.gpio, this.drive, this.level, this.volts);

  /// Nanoseconds since power-on.
  final int time;
  final int gpio;
  final Drive drive;

  /// The level the net reads, or null when it floats.
  final bool? level;
  final double volts;

  @override
  String toString() =>
      'PinChange(${time}ns GPIO$gpio ${drive.name} '
      '${level == null ? 'floating' : (level! ? 'high' : 'low')})';
}

class BoardPin {
  BoardPin({
    required this.gpio,
    required this.label,
    required this.family,
    required this.net,
    required this.driver,
    required this.now,
  }) {
    net.listen((_) => _levelChanged());
    _lastLevel = net.level;
  }

  final int gpio;

  /// What the board calls it: "D9", "A0", "GP15".
  final String label;
  final PinFamily family;
  final Net net;
  final Driver driver;
  final int Function() now;

  Drive _drive = Drive.floating;
  bool? _lastLevel;
  bool _setting = false;

  /// The chip's input: called when the level the pin reads changes.
  void Function(bool? level)? onInput;

  /// Called on every drive or level change, for the pin history.
  void Function(PinChange change)? onChange;

  /// Called when the program reads this pin while it floats.
  void Function(BoardPin pin)? onFloatingRead;

  /// Whether the program has set this pin as an output.
  bool get isOutput => _drive == Drive.high || _drive == Drive.low;

  Drive get drive => _drive;
  bool? get level => net.level;
  double get volts => net.voltage;

  void setDrive(Drive drive) {
    if (drive == _drive) return;
    _drive = drive;
    _setting = true;
    switch (drive) {
      case Drive.high:
        driver.set(family.volts, family.outputOhms);
      case Drive.low:
        driver.set(0, family.outputOhms);
      case Drive.pullUp:
        driver.set(family.volts, family.pullUpOhms, strong: false);
      case Drive.pullDown:
        final ohms = family.pullDownOhms;
        if (ohms == null) {
          driver.release();
        } else {
          driver.set(0, ohms, strong: false);
        }
      case Drive.floating:
        driver.release();
    }
    _setting = false;
    _emit();
  }

  /// The chip read this pin. Returns the level it reads, which is noise
  /// from [noise] when the pin floats.
  bool read(bool Function() noise) {
    final l = net.level;
    if (l != null) return l;
    if (!isOutput) onFloatingRead?.call(this);
    return noise();
  }

  void _levelChanged() {
    final l = net.level;
    if (l == _lastLevel) return;
    _lastLevel = l;
    onInput?.call(l);
    if (!_setting) _emit();
  }

  void _emit() =>
      onChange?.call(PinChange(now(), gpio, _drive, net.level, net.voltage));
}
