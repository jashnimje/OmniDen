/// SPI at byte level: the controller shifts a byte out on MOSI and the
/// selected device shifts one back on MISO.
library;

/// A part on an SPI bus, chosen by its chip-select line.
abstract class SpiDevice {
  /// True while its chip select is held low.
  bool get spiSelected;

  /// One byte each way.
  int spiTransfer(int mosi);
}

/// A device with no chip select, such as a shift register: it shifts in
/// every byte on the bus, whichever device is selected.
abstract interface class SpiListener implements SpiDevice {}

/// How the controller clocks a byte out: the time of one bit, the clock's
/// resting level (CPOL), which clock edge the data is read on (CPHA), and
/// the bit order.
class SpiClocking {
  const SpiClocking({
    this.bitNs = 1000,
    this.cpol = false,
    this.cpha = false,
    this.msbFirst = true,
  });

  /// 1 MHz, mode 0, the highest bit first: what an SPI library does with
  /// no settings of its own.
  static const standard = SpiClocking();

  final int bitNs;

  /// The clock rests high.
  final bool cpol;

  /// The data is read on the clock's second edge of each bit, not its
  /// first.
  final bool cpha;
  final bool msbFirst;

  /// The SPI mode number, 0 to 3.
  int get mode => (cpol ? 2 : 0) | (cpha ? 1 : 0);

  /// The clock frequency in hertz.
  double get hz => 1e9 / bitNs;
}

class SpiBus {
  final List<SpiDevice> _devices = [];

  /// Bytes moved, newest last, as (mosi, miso).
  final List<(int, int)> log = [];
  int logLimit = 256;

  /// Told of every byte moved, with how it was clocked and whether a
  /// selected device answered on MISO, so the runner can record the bus
  /// lines in its pin history.
  void Function(int mosi, int miso, SpiClocking clocking, bool answered)?
  onTransfer;

  void attach(SpiDevice device) => _devices.add(device);

  /// Shifts [mosi] out, clocked as [clocking] says. The selected device
  /// answers on MISO; a device with no chip select hears every byte too.
  /// With nothing selected MISO floats high, so the controller reads 0xff.
  int transfer(int mosi, {SpiClocking clocking = SpiClocking.standard}) {
    int? miso;
    for (final d in _devices) {
      if (d.spiSelected && miso == null) {
        miso = d.spiTransfer(mosi & 0xff) & 0xff;
      } else if (d is SpiListener) {
        d.spiTransfer(mosi & 0xff);
      }
    }
    final answered = miso != null;
    miso ??= 0xff;
    log.add((mosi & 0xff, miso));
    if (log.length > logLimit) log.removeAt(0);
    onTransfer?.call(mosi & 0xff, miso, clocking, answered);
    return miso;
  }
}
