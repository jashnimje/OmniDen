/// UART at byte level: a chip's serial port, the serial monitor on the
/// computer end of USB, and any part wired to the TX and RX pins.
library;

/// One end of a serial link.
abstract class UartEndpoint {
  /// A byte arrived.
  void uartReceive(int byte);
}

/// A serial link between a chip's port and what listens to it.
///
/// [send] carries a byte from the chip to every listener. [deliver] carries
/// a byte to the chip; the chip side sets [toChip] to accept it and queues
/// what it cannot take yet.
class UartBus {
  final List<UartEndpoint> _listeners = [];

  /// The chip's receiver. Returns false while it is still busy with the
  /// last byte; the bus keeps the byte and offers it again on [drain].
  bool Function(int byte)? toChip;

  final List<int> _pending = [];

  /// The baud rate the chip set, or null before it did.
  int? baud;

  void attach(UartEndpoint endpoint) => _listeners.add(endpoint);

  /// A byte from the chip.
  void send(int byte) {
    for (final l in _listeners) {
      l.uartReceive(byte & 0xff);
    }
  }

  /// A byte to the chip.
  void deliver(int byte) {
    _pending.add(byte & 0xff);
    drain();
  }

  /// Offers queued bytes to the chip until it is busy.
  void drain() {
    final take = toChip;
    if (take == null) return;
    while (_pending.isNotEmpty) {
      if (!take(_pending.first)) return;
      _pending.removeAt(0);
    }
  }

  int get queued => _pending.length;

  void clear() => _pending.clear();
}
