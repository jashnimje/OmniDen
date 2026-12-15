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

class SpiBus {
  final List<SpiDevice> _devices = [];

  /// Bytes moved, newest last, as (mosi, miso).
  final List<(int, int)> log = [];
  int logLimit = 256;

  void attach(SpiDevice device) => _devices.add(device);

  /// Shifts [mosi] out. With no device selected MISO floats high, so the
  /// controller reads 0xff.
  int transfer(int mosi) {
    var miso = 0xff;
    for (final d in _devices) {
      if (d.spiSelected) {
        miso = d.spiTransfer(mosi & 0xff) & 0xff;
        break;
      }
    }
    log.add((mosi & 0xff, miso));
    if (log.length > logLimit) log.removeAt(0);
    return miso;
  }
}
