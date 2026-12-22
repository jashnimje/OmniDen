/// The RC522 RFID reader (an MFRC522 chip on SPI) and the MIFARE Classic
/// 1K cards a person taps on it.
///
/// The reader answers at register level, as the chip does: the FIFO, the
/// command register, the interrupt bits, the CRC coprocessor, the timer
/// that ends a wait for a card, and the MFAuthent command. So the
/// interpreter's port of the MFRC522 library and the compiled library on
/// the Uno's chip model both talk to it the same way. Its registers and
/// reset values are from the NXP MFRC522 datasheet (rev 3.9), section 9.
///
/// A card answers ISO 14443-A: REQA and WUPA, the cascade level 1
/// anticollision and select, HLTA, and the MIFARE Classic commands READ,
/// WRITE, INCREMENT, DECREMENT, RESTORE and TRANSFER after a key A or key B
/// authentication of the block's sector.
///
/// Crypto1, the cipher on the air after an authentication, is left out
/// because no sketch can see it. The MFRC522 enciphers and deciphers in
/// its own hardware, so its FIFO always holds plain bytes, and the library
/// never touches the cipher stream. What a sketch can see is modelled: the
/// MFCrypto1On bit in Status2Reg, a wrong key timing out and sending the
/// card back to idle, a block outside the authenticated sector refused,
/// and the need to authenticate again after HaltA or PCD_StopCrypto1.
library;

import 'package:omniden_interp/omniden_interp.dart';

import '../bus/spi.dart';
import '../core/time.dart';
import '../electrical/network.dart';
import 'part.dart';

/// The cards tapped on the readers of one circuit.
class _Field {
  final List<RfidCardModel> cards = [];
}

final _fields = Expando<_Field>('rfid');
_Field _field(PartModel p) => _fields[p.ctx.network] ??= _Field();

/// ISO 14443-A's CRC_A, preset 0x6363, low byte first.
List<int> crcA(List<int> data, {int preset = 0x6363}) {
  var crc = preset;
  for (var b in data) {
    b = (b ^ (crc & 0xFF)) & 0xFF;
    b = (b ^ (b << 4)) & 0xFF;
    crc = ((crc >> 8) ^ (b << 8) ^ (b << 3) ^ (b >> 4)) & 0xFFFF;
  }
  return [crc & 0xFF, crc >> 8];
}

/// What a card sends back: bytes, and how many bits of the last count (0
/// for all eight).
typedef CardReply = (List<int> bytes, int lastBits);

/// A MIFARE Classic 1K card: 16 sectors of four 16-byte blocks, each
/// sector's last block holding its keys and access bits.
class RfidCardModel extends PartModel {
  RfidCardModel(super.spec, super.kind) {
    _format();
  }

  final List<List<int>> blocks = List.generate(64, (_) => List.filled(16, 0));
  bool tapped = false;
  _Card _state = _Card.idle;
  int? _authSector;
  int? _pendingWrite;
  (int, int)? _pendingValue;
  int? _transferValue;
  int reads = 0, writes = 0;

  static const transportKey = [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF];

  List<int> get uid {
    final text = (prop('uid') as String).replaceAll(RegExp('[^0-9a-fA-F]'), '');
    return [
      for (var i = 0; i + 1 < text.length && i < 8; i += 2)
        int.parse(text.substring(i, i + 2), radix: 16),
    ];
  }

  int get _bcc => uid.fold(0, (a, b) => a ^ b);

  void _format() {
    final u = uid;
    blocks[0]
      ..setRange(0, 4, u)
      ..[4] = u.fold(0, (a, b) => a ^ b)
      ..[5] = 0x08
      ..[6] = 0x04
      ..[7] = 0x00;
    for (var s = 0; s < 16; s++) {
      blocks[s * 4 + 3] = [
        ...transportKey, 0xFF, 0x07, 0x80, 0x69, ...transportKey, //
      ];
    }
  }

  @override
  void addElements() {}

  @override
  void start() => _field(this).cards.add(this);

  void _leave() {
    _state = _Card.idle;
    _authSector = null;
    _pendingWrite = null;
    _pendingValue = null;
  }

  bool get authenticated => _authSector != null;

  /// MFAuthent: [keyA] or key B for [block]'s sector, with the card's UID.
  bool authenticate(bool keyA, int block, List<int> key, List<int> uidTail) {
    if (_state != _Card.active || block > 63) {
      _leave();
      return false;
    }
    final trailer = blocks[(block ~/ 4) * 4 + 3];
    final want = keyA ? trailer.sublist(0, 6) : trailer.sublist(10, 16);
    var ok = uidTail.length == 4;
    for (var i = 0; i < 4 && ok; i++) {
      ok = uidTail[i] == uid[uid.length - 4 + i];
    }
    for (var i = 0; i < 6 && ok; i++) {
      ok = key[i] == want[i];
    }
    if (!ok) {
      _leave();
      return false;
    }
    _authSector = block ~/ 4;
    return true;
  }

  void stopCrypto() => _authSector = null;

  static bool _crcOk(List<int> f) {
    if (f.length < 3) return false;
    final c = crcA(f.sublist(0, f.length - 2));
    return c[0] == f[f.length - 2] && c[1] == f[f.length - 1];
  }

  static const CardReply _ack = ([0x0A], 4);
  static const CardReply _nack = ([0x04], 4);

  CardReply _withCrc(List<int> b) => ([...b, ...crcA(b)], 0);

  /// The card's reply to a frame of [data], whose last byte has [lastBits]
  /// bits (0 for all eight), or null for no reply.
  CardReply? exchange(List<int> data, int lastBits) {
    if (!tapped || data.isEmpty) return null;
    final cmd = data[0];
    if (lastBits == 7 && data.length == 1) {
      if (cmd == Rc522.reqa && _state == _Card.idle ||
          cmd == Rc522.wupa && (_state == _Card.idle || _state == _Card.halt)) {
        _state = _Card.ready;
        _authSector = null;
        return ([0x04, 0x00], 0);
      }
      return null;
    }
    if (cmd == Rc522.selCl1 && data.length >= 2) {
      if (_state != _Card.ready && _state != _Card.active) return null;
      final nvb = data[1];
      if (nvb == 0x20) return ([...uid.take(4), _bcc], 0);
      if (nvb == 0x70 && data.length == 9 && _crcOk(data)) {
        for (var i = 0; i < 4; i++) {
          if (data[2 + i] != uid[i]) return null;
        }
        _state = _Card.active;
        return _withCrc([0x08]);
      }
      return null;
    }
    if (_state != _Card.active) return null;
    // The data half of a write or a value command.
    final w = _pendingWrite;
    if (w != null) {
      _pendingWrite = null;
      if (data.length != 18 || !_crcOk(data)) return _nack;
      blocks[w].setRange(0, 16, data.sublist(0, 16));
      writes++;
      changed();
      return _ack;
    }
    final v = _pendingValue;
    if (v != null) {
      _pendingValue = null;
      if (data.length != 6 || !_crcOk(data)) return null;
      final delta = (data[0] | data[1] << 8 | data[2] << 16 | data[3] << 24)
          .toSigned(32);
      final value = _value(v.$2);
      if (value == null) return null;
      _transferValue = switch (v.$1) {
        Rc522.mfIncrement => (value + delta).toSigned(32),
        Rc522.mfDecrement => (value - delta).toSigned(32),
        _ => value,
      };
      return null;
    }
    if (!_crcOk(data)) return null;
    switch (cmd) {
      case Rc522.hlta:
        _state = _Card.halt;
        _authSector = null;
        return null;
      case Rc522.mfRead:
        final b = data[1];
        if (!_inSector(b)) return _nack;
        reads++;
        final out = List.of(blocks[b]);
        // Key A never reads back; the trailer shows zeros in its place.
        if (b % 4 == 3) out.fillRange(0, 6, 0);
        return _withCrc(out);
      case Rc522.mfWrite:
        final b = data[1];
        if (!_inSector(b) || b == 0) return _nack;
        _pendingWrite = b;
        return _ack;
      case Rc522.mfIncrement || Rc522.mfDecrement || Rc522.mfRestore:
        final b = data[1];
        if (!_inSector(b) || _value(b) == null) return _nack;
        _pendingValue = (cmd, b);
        return _ack;
      case Rc522.mfTransfer:
        final b = data[1];
        final t = _transferValue;
        if (!_inSector(b) || t == null || b == 0) return _nack;
        final bytes = [for (var i = 0; i < 4; i++) (t >> (8 * i)) & 0xFF];
        blocks[b] = [
          ...bytes, ...bytes.map((x) => ~x & 0xFF), ...bytes, //
          b, ~b & 0xFF, b, ~b & 0xFF,
        ];
        writes++;
        changed();
        return _ack;
    }
    return _nack;
  }

  bool _inSector(int block) =>
      block >= 0 && block < 64 && _authSector == block ~/ 4;

  /// The value a value block holds, or null when the block is not one.
  int? _value(int block) {
    final b = blocks[block];
    for (var i = 0; i < 4; i++) {
      if (b[i] != b[8 + i] || b[i] != (~b[4 + i] & 0xFF)) return null;
    }
    return (b[0] | b[1] << 8 | b[2] << 16 | b[3] << 24).toSigned(32);
  }

  @override
  void control(String name, Object? value) {
    if (name != 'tapped') return super.control(name, value);
    tapped = value == true;
    if (!tapped) _leave();
    changed();
  }

  @override
  Map<String, Object?> get controlValues => {'tapped': tapped};

  String get uidText => uid
      .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(' ');

  @override
  Map<String, Object?> get state => {
    'tapped': tapped,
    'uid': uidText,
    'reads': reads,
    'writes': writes,
    'block1': blocks[1],
  };
}

enum _Card { idle, ready, active, halt }

/// The RC522 module: an MFRC522 on SPI, run from 3.3 V.
class Mfrc522ReaderModel extends PartModel implements SpiDevice {
  Mfrc522ReaderModel(super.spec, super.kind);

  final List<int> regs = List.filled(64, 0);
  final List<int> _fifo = [];
  final List<int> _mem = List.filled(25, 0);
  int? _address;
  bool _reading = false;
  int? _timeoutAt;
  bool _wasReset = false;
  int transceives = 0;

  static const version = 0x92;

  @override
  void addElements() {
    // About 10 mA from 3.3 V while it drives its antenna.
    element(Resistor(id, net('vcc'), net('gnd'), 330));
  }

  @override
  void start() {
    _reset();
    net('sda').listen((n) {
      if (n.level == false) {
        _address = null;
        _reading = false;
      }
    });
    net('rst').listen((n) {
      final low = n.level == false;
      if (low) {
        _wasReset = true;
      } else if (_wasReset) {
        _wasReset = false;
        _reset();
      }
    });
  }

  bool get _poweredDown => net('rst').level == false;

  @override
  bool get spiSelected => powered && !_poweredDown && net('sda').level == false;

  void _reset() {
    regs.fillRange(0, 64, 0);
    const resets = {
      0x01: 0x20, 0x02: 0x80, 0x04: 0x14, 0x07: 0x21, 0x0B: 0x08, //
      0x0C: 0x10, 0x0E: 0x80, 0x11: 0x3F, 0x14: 0x80, 0x16: 0x10,
      0x17: 0x84, 0x18: 0x84, 0x19: 0x4D, 0x1C: 0x62, 0x1F: 0xEB,
      0x21: 0xFF, 0x22: 0xFF, 0x24: 0x26, 0x26: 0x48, 0x27: 0x88,
      0x28: 0x20, 0x29: 0x20, 0x37: version,
    };
    for (final MapEntry(:key, :value) in resets.entries) {
      regs[key] = value;
    }
    _fifo.clear();
    _timeoutAt = null;
  }

  int _reg(int r) => r >> 1;

  @override
  int spiTransfer(int mosi) {
    final a = _address;
    if (a == null) {
      _address = (mosi >> 1) & 0x3F;
      _reading = mosi & 0x80 != 0;
      return 0;
    }
    if (_reading) {
      final out = _read(a);
      _address = (mosi >> 1) & 0x3F;
      return out;
    }
    _write(a, mosi);
    return 0;
  }

  /// The timer has run out on a wait for a card that never answered.
  void _checkTimer() {
    final t = _timeoutAt;
    if (t != null && ctx.clock.now >= t) {
      _timeoutAt = null;
      regs[_reg(Rc522Reg.comIrq)] |= 0x01;
    }
  }

  int _read(int r) {
    _checkTimer();
    switch (r << 1) {
      case Rc522Reg.fifoData:
        return _fifo.isEmpty ? 0 : _fifo.removeAt(0);
      case Rc522Reg.fifoLevel:
        return _fifo.length;
    }
    return regs[r];
  }

  void _write(int r, int v) {
    switch (r << 1) {
      case Rc522Reg.fifoData:
        if (_fifo.length < 64) {
          _fifo.add(v);
        } else {
          regs[_reg(Rc522Reg.error)] |= 0x10;
        }
        return;
      case Rc522Reg.fifoLevel:
        if (v & 0x80 != 0) {
          _fifo.clear();
          regs[_reg(Rc522Reg.error)] &= ~0x10;
        }
        return;
      case Rc522Reg.comIrq:
        final mask = v & 0x7F;
        regs[r] = v & 0x80 != 0 ? regs[r] | mask : regs[r] & ~mask;
        return;
      case Rc522Reg.divIrq:
        final mask = v & 0x7F;
        regs[r] = v & 0x80 != 0 ? regs[r] | mask : regs[r] & ~mask;
        return;
      case Rc522Reg.status2:
        if (v & 0x08 == 0) {
          for (final c in _field(this).cards) {
            c.stopCrypto();
          }
        }
        regs[r] = v;
        return;
      case Rc522Reg.command:
        regs[r] = (v & 0x30) | (v & 0x0F);
        _command(v & 0x0F);
        return;
      case Rc522Reg.bitFraming:
        regs[r] = v & 0x7F;
        if (v & 0x80 != 0 &&
            regs[_reg(Rc522Reg.command)] & 0x0F == Rc522.transceive) {
          _transceive();
        }
        return;
    }
    regs[r] = v & 0xFF;
  }

  void _command(int cmd) {
    switch (cmd) {
      case Rc522.idle:
        _timeoutAt = null;
      case Rc522.softReset:
        _reset();
      case Rc522.mem:
        for (var i = 0; i < 25; i++) {
          _mem[i] = _fifo.isEmpty ? 0 : _fifo.removeAt(0);
        }
        regs[_reg(Rc522Reg.command)] = 0x20;
      case Rc522.calcCrc:
        if (regs[_reg(Rc522Reg.autoTest)] & 0x0F == 0x09) {
          _fifo
            ..clear()
            ..addAll(Rc522.selfTestV2);
        } else {
          final preset = switch (regs[_reg(Rc522Reg.mode)] & 0x03) {
            0 => 0x0000,
            1 => 0x6363,
            2 => 0xA671,
            _ => 0xFFFF,
          };
          final c = crcA(_fifo, preset: preset);
          _fifo.clear();
          regs[_reg(Rc522Reg.crcResultL)] = c[0];
          regs[_reg(Rc522Reg.crcResultH)] = c[1];
        }
        regs[_reg(Rc522Reg.divIrq)] |= 0x04;
      case Rc522.mfAuthent:
        _authenticate();
    }
  }

  bool get _antennaOn => regs[_reg(Rc522Reg.txControl)] & 0x03 == 0x03;

  RfidCardModel? get _card {
    if (!_antennaOn) return null;
    for (final c in _field(this).cards) {
      if (c.tapped) return c;
    }
    return null;
  }

  /// The wait the timer sets for a reply: TPrescaler and TReload, at the
  /// chip's 13.56 MHz.
  int get _timeoutNs {
    final pre =
        ((regs[_reg(Rc522Reg.tMode)] & 0x0F) << 8) |
        regs[_reg(Rc522Reg.tPrescaler)];
    final reload =
        (regs[_reg(Rc522Reg.tReloadH)] << 8) | regs[_reg(Rc522Reg.tReloadL)];
    final ns = ((2 * pre + 1) * (reload + 1) * 1e9 / 13.56e6).round();
    return ns <= 0 ? nsPerMs : ns;
  }

  void _noReply() {
    regs[_reg(Rc522Reg.comIrq)] |= 0x40;
    _timeoutAt = ctx.clock.now + _timeoutNs;
  }

  void _transceive() {
    transceives++;
    final framing = regs[_reg(Rc522Reg.bitFraming)];
    final lastBits = framing & 0x07;
    final sent = List.of(_fifo);
    _fifo.clear();
    regs[_reg(Rc522Reg.error)] = 0;
    final reply = _card?.exchange(sent, lastBits);
    if (reply == null) {
      _noReply();
      return;
    }
    _fifo.addAll(reply.$1);
    regs[_reg(Rc522Reg.control)] =
        (regs[_reg(Rc522Reg.control)] & ~0x07) | reply.$2;
    regs[_reg(Rc522Reg.comIrq)] |= 0x60;
    changed();
  }

  void _authenticate() {
    final data = List.of(_fifo);
    _fifo.clear();
    final card = _card;
    final ok =
        card != null &&
        data.length >= 12 &&
        (data[0] == Rc522.authKeyA || data[0] == Rc522.authKeyB) &&
        card.authenticate(
          data[0] == Rc522.authKeyA,
          data[1],
          data.sublist(2, 8),
          data.sublist(8, 12),
        );
    if (!ok) {
      _noReply();
      return;
    }
    regs[_reg(Rc522Reg.status2)] |= 0x08;
    regs[_reg(Rc522Reg.comIrq)] |= 0x10;
    regs[_reg(Rc522Reg.command)] = 0x20;
  }

  @override
  Map<String, Object?> get state => {
    'powered': powered,
    'antenna': _antennaOn,
    'card': _card?.uidText,
    'transceives': transceives,
  };
}
