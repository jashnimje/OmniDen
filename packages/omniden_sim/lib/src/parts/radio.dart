/// Parts that talk over the air instead of a wire: an IR LED, an IR
/// receiver and a handheld IR remote, a 433 MHz transmitter and receiver,
/// and a remote-controlled mains socket with its own handset.
///
/// Each circuit has one infrared room and one 433 MHz band. A part that
/// sends lights the room or keys the band, and every receiver in the same
/// circuit hears it, so a code the board sends reaches a receiver beside it
/// and a remote's button press reaches the board's receiver.
library;

import 'package:omniden_interp/omniden_interp.dart';

import '../core/time.dart';
import '../electrical/network.dart';
import 'part.dart';

/// A shared medium: who is sending now, and who listens.
class _Air {
  final Set<Object> _senders = {};
  final List<void Function(bool on, int at)> _listeners = [];

  bool get on => _senders.isNotEmpty;

  void listen(void Function(bool on, int at) l) => _listeners.add(l);

  void send(Object who, bool keyed, int at) {
    final was = on;
    if (keyed) {
      _senders.add(who);
    } else {
      _senders.remove(who);
    }
    if (on != was) {
      for (final l in List.of(_listeners)) {
        l(on, at);
      }
    }
  }
}

final _irRooms = Expando<_Air>('ir');
final _rfBands = Expando<_Air>('rf433');

_Air _irRoom(PartModel p) => _irRooms[p.ctx.network] ??= _Air();
_Air _rfBand(PartModel p) => _rfBands[p.ctx.network] ??= _Air();

// ------------------------------------------------------------------ IR

/// An infrared LED (940 nm). It lights while current flows through it, so
/// the carrier the board switches on its transistor reaches the room.
class IrLedModel extends PartModel {
  IrLedModel(super.spec, super.kind);

  late final Diode diode;
  bool _lit = false;
  int flashes = 0;

  /// The current above which the LED gives enough light to be seen.
  static const litAmps = 0.001;

  @override
  void addElements() {
    diode = element(
      Diode(
        id,
        net('anode'),
        net('cathode'),
        forwardVolts: number('vf'),
        seriesOhms: 2,
      ),
    );
  }

  @override
  void start() {
    (diode.anode.group ?? diode.cathode.group)?.onSolved((_) => _check());
    _check();
  }

  void _check() {
    final lit = diode.current > litAmps;
    if (lit == _lit) return;
    _lit = lit;
    if (lit) flashes++;
    _irRoom(this).send(this, lit, ctx.clock.now);
    changed();
  }

  @override
  Map<String, Object?> get state => {
    'lit': _lit,
    'current_ma': diode.current * 1000,
    'flashes': flashes,
  };
}

/// An IR receiver module (TSOP38238, VS1838B): it takes the carrier out of
/// the light it sees, and pulls OUT low while light at the carrier
/// arrives. OUT has a pull-up, so it idles high. Its output lags the light
/// by [latencyUs], as the module's filter does, by the same amount at the
/// start and the end of each burst, so the marks keep their length.
///
/// It also decodes what it hears, NEC, RC5 or Sony, so the bench shows the
/// last code.
class IrReceiverModel extends PartModel {
  IrReceiverModel(super.spec, super.kind);

  late final Driver out;
  bool _low = false;
  int _lastOn = 0, _lastOff = 0;
  bool _lit = false;
  SimEvent? _fall;

  final List<int> _times = [];
  int? _edgeAt;
  SimEvent? _frameEnd;

  /// The last code it heard, as "NEC address 0x0 command 0x45".
  String? lastCode;
  int codes = 0;

  static const latencyUs = 100;
  static const outVolts = 5.0;

  @override
  void addElements() {
    element(Resistor(id, net('vcc'), net('gnd'), 3000));
    out = driver('out');
  }

  @override
  void start() {
    _setLow(false);
    _irRoom(this).listen(_light);
  }

  double get _high => supplyVolts.clamp(0, outVolts).toDouble();

  void _setLow(bool low) {
    _low = low;
    if (!powered) {
      out.release();
      return;
    }
    // An open-collector output with a 30 kOhm pull-up inside.
    if (low) {
      out.set(0, 50);
    } else {
      out.set(_high, 30000, strong: false);
    }
    _record(low);
    changed();
  }

  void _light(bool on, int at) {
    if (!powered) return;
    _lit = on;
    if (on) {
      _lastOn = at;
      if (!_low && _fall == null) {
        _fall = ctx.clock.at(at + latencyUs * nsPerUs, () {
          _fall = null;
          _setLow(true);
        });
      }
    } else {
      _lastOff = at;
      final from = at;
      ctx.clock.at(at + latencyUs * nsPerUs, () {
        // Dark the whole time since: the burst is over.
        if (!_lit && _lastOff == from && _lastOn < from && _low) {
          _setLow(false);
        }
      });
    }
  }

  void _record(bool low) {
    final now = ctx.clock.now ~/ nsPerUs;
    final at = _edgeAt;
    if (at == null) {
      if (!low) return;
      _edgeAt = now;
      _times.clear();
    } else {
      _times.add(now - at);
      _edgeAt = now;
    }
    ctx.clock.cancel(_frameEnd);
    if (!low) {
      _frameEnd = ctx.clock.after(8 * nsPerMs, _decode);
    }
  }

  void _decode() {
    _edgeAt = null;
    final f = IrDecode.frame(_times);
    if (f == null) return;
    codes++;
    if (!f.repeat) lastCode = '$f';
    changed();
  }

  @override
  Map<String, Object?> get state => {
    'out': !_low,
    'receiving': _low,
    'last_code': lastCode,
    'codes': codes,
    'powered': powered,
  };
}

/// The 21 keys of the common mini remote, and the NEC command each sends.
const irRemoteKeys = {
  'ch_minus': 0x45, 'ch': 0x46, 'ch_plus': 0x47, 'prev': 0x44, //
  'next': 0x40, 'play': 0x43, 'vol_minus': 0x07, 'vol_plus': 0x15,
  'eq': 0x09, '0': 0x16, '100_plus': 0x19, '200_plus': 0x0D, '1': 0x0C,
  '2': 0x18, '3': 0x5E, '4': 0x08, '5': 0x1C, '6': 0x5A, '7': 0x42,
  '8': 0x52, '9': 0x4A,
};

/// A handheld IR remote. Pressing a key sends its frame into the room, in
/// the remote's protocol and address; holding it sends the repeats a real
/// remote sends (NEC's short repeat frame, a whole frame for RC5 and Sony).
class IrRemoteModel extends PartModel {
  IrRemoteModel(super.spec, super.kind);

  String? held;
  final List<SimEvent> _pending = [];
  int sent = 0;
  int _toggle = 0;

  IrProtocol get protocol => switch (prop('protocol')) {
    'rc5' => IrProtocol.rc5,
    'sony' => IrProtocol.sony,
    _ => IrProtocol.nec,
  };

  int get address => (prop('address') as num).toInt();

  @override
  void addElements() {}

  /// Sends the frame for [command] once, starting now.
  void send(int command) => _schedule(_frame(command, first: true), 0);

  List<int> _frame(int command, {required bool first}) => switch (protocol) {
    IrProtocol.nec =>
      first
          ? IrEncode.nec(IrEncode.necData(address, command))
          : IrEncode.necRepeat,
    IrProtocol.rc5 => IrEncode.rc5(
      IrEncode.rc5Data(address, command, toggle: _toggle == 1),
    ),
    IrProtocol.sony => IrEncode.sony((address << 7) | (command & 0x7F), 12),
  };

  int get _period => switch (protocol) {
    IrProtocol.nec => IrTiming.necPeriod,
    IrProtocol.rc5 => IrTiming.rc5Period,
    IrProtocol.sony => IrTiming.sonyPeriod,
  };

  void _schedule(List<int> times, int startUs) {
    final room = _irRoom(this);
    var t = ctx.clock.now + startUs * nsPerUs;
    for (var i = 0; i < times.length; i++) {
      final on = i.isEven;
      final at = t;
      _pending.add(ctx.clock.at(at, () => room.send(this, on, at)));
      t += times[i] * nsPerUs;
    }
    final end = t;
    _pending.add(ctx.clock.at(end, () => room.send(this, false, end)));
    sent++;
  }

  void press(String key) {
    final command = irRemoteKeys[key];
    if (command == null) return;
    held = key;
    _toggle ^= 1;
    send(command);
    _repeat(command, 1);
    changed();
  }

  void _repeat(int command, int n) {
    _pending.add(
      ctx.clock.after(_period * nsPerUs, () {
        if (held == null || irRemoteKeys[held] != command) return;
        _schedule(_frame(command, first: false), 0);
        _repeat(command, n + 1);
      }),
    );
  }

  void release() {
    held = null;
    changed();
  }

  @override
  void control(String name, Object? value) {
    if (name == 'send' && value is String) {
      final v = int.tryParse(value.replaceFirst('0x', ''), radix: 16);
      if (v != null) send(v & 0xFF);
      return;
    }
    if (!irRemoteKeys.containsKey(name)) return super.control(name, value);
    if (value == true) {
      press(name);
    } else if (held == name) {
      release();
    }
  }

  @override
  Map<String, Object?> get state => {
    'held': held,
    'protocol': prop('protocol'),
    'address': address,
    'sent': sent,
  };
}

// --------------------------------------------------------------- 433 MHz

/// A 433 MHz on-off keyed transmitter (FS1000A): it sends the carrier
/// while DATA is high and it has power.
class RfTransmitterModel extends PartModel {
  RfTransmitterModel(super.spec, super.kind);

  bool _keyed = false;
  int bursts = 0;

  @override
  void addElements() {
    element(Resistor(id, net('vcc'), net('gnd'), 50000));
  }

  @override
  void start() {
    net('data').listen((_) => _update());
    for (final n in [net('vcc'), net('gnd')]) {
      n.group?.onSolved((_) => _update());
    }
    _update();
  }

  void _update() {
    final keyed = powered && net('data').level == true;
    if (keyed == _keyed) return;
    _keyed = keyed;
    if (keyed) bursts++;
    _rfBand(this).send(this, keyed, ctx.clock.now);
    changed();
  }

  @override
  Map<String, Object?> get state => {'sending': _keyed, 'bursts': bursts};
}

/// The delay between the carrier and a receiver's DATA following it.
const rfLatencyUs = 20;

/// A 433 MHz superheterodyne receiver (RXB6, XY-MK-5V): DATA is high while
/// it hears a carrier and low otherwise. It decodes what it hears the way
/// RCSwitch does, so the bench shows the last code.
class RfReceiverModel extends PartModel {
  RfReceiverModel(super.spec, super.kind);

  late final Driver data;
  final RcDecoder _decoder = RcDecoder();
  int _lastEdge = 0;
  RcReceived? last;
  bool _high = false;

  @override
  void addElements() {
    element(Resistor(id, net('vcc'), net('gnd'), 1000));
    data = driver('data');
  }

  @override
  void start() {
    _drive(false);
    _rfBand(this).listen((on, at) {
      ctx.clock.at(at + rfLatencyUs * nsPerUs, () => _drive(on));
    });
  }

  void _drive(bool high) {
    if (!powered) {
      data.release();
      return;
    }
    _high = high;
    data.set(high ? supplyVolts.clamp(0, 5.0).toDouble() : 0, 100);
    final now = ctx.clock.now ~/ nsPerUs;
    final got = _decoder.edge(now - _lastEdge);
    _lastEdge = now;
    if (got != null) {
      last = got;
      changed();
    }
  }

  @override
  Map<String, Object?> get state => {
    'data': _high,
    'last_code': last?.value,
    'last_bits': last?.bits,
    'last_protocol': last?.protocol,
  };
}

/// A remote-controlled mains socket and its handset. It listens on 433
/// MHz and switches on when it hears its on code and off at its off code,
/// from its handset or from the board. Pressing the handset's buttons
/// sends the codes, ten times each as a real handset does.
class RfSocketModel extends PartModel {
  RfSocketModel(super.spec, super.kind);

  final RcDecoder _decoder = RcDecoder();
  int _lastEdge = 0;
  bool _carrier = false;
  bool on = false;
  int switches = 0;

  int get onCode => (prop('on_code') as num).toInt();
  int get offCode => (prop('off_code') as num).toInt();
  int get bits => (prop('bits') as num).toInt();
  RcProtocol get protocol => rcProtocols[(prop('protocol') as num).toInt() - 1];

  @override
  void addElements() {}

  @override
  void start() {
    _rfBand(this).listen((keyed, at) {
      ctx.clock.at(at + rfLatencyUs * nsPerUs, () => _heard(keyed));
    });
  }

  void _heard(bool keyed) {
    if (keyed == _carrier) return;
    _carrier = keyed;
    final now = ctx.clock.now ~/ nsPerUs;
    final got = _decoder.edge(now - _lastEdge);
    _lastEdge = now;
    if (got == null || got.bits != bits) return;
    if (got.value == onCode && !on) {
      on = true;
      switches++;
      changed();
    } else if (got.value == offCode && on) {
      on = false;
      switches++;
      changed();
    }
  }

  /// The handset sends [code], ten repeats, starting now.
  void sendCode(int code) {
    final band = _rfBand(this);
    var t = ctx.clock.now;
    final pulses = rcPulses(code, bits, protocol);
    for (var r = 0; r < 10; r++) {
      for (final (high, us) in pulses) {
        final at = t;
        ctx.clock.at(at, () => band.send(this, high, at));
        t += us * nsPerUs;
      }
    }
    final end = t;
    ctx.clock.at(end, () => band.send(this, false, end));
  }

  @override
  void control(String name, Object? value) {
    switch (name) {
      case 'press_on' when value == true:
        sendCode(onCode);
      case 'press_off' when value == true:
        sendCode(offCode);
      case 'press_on' || 'press_off':
        break;
      default:
        super.control(name, value);
    }
  }

  @override
  Map<String, Object?> get state => {
    'on': on,
    'switches': switches,
    'on_code': onCode,
    'off_code': offCode,
  };
}
