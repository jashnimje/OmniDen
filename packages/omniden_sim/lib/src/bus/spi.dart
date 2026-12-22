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

class SpiBus {
  final List<SpiDevice> _devices = [];

  /// Bytes moved, newest last, as (mosi, miso).
  final List<(int, int)> log = [];
  int logLimit = 256;

  void attach(SpiDevice device) => _devices.add(device);

  /// Shifts [mosi] out. The selected device answers on MISO; a device with
  /// no chip select hears every byte too. With nothing selected MISO floats
  /// high, so the controller reads 0xff.
  int transfer(int mosi) {
    int? miso;
    for (final d in _devices) {
      if (d.spiSelected && miso == null) {
        miso = d.spiTransfer(mosi & 0xff) & 0xff;
      } else if (d is SpiListener) {
        d.spiTransfer(mosi & 0xff);
      }
    }
    miso ??= 0xff;
    log.add((mosi & 0xff, miso));
    if (log.length > logLimit) log.removeAt(0);
    return miso;
  }
}
