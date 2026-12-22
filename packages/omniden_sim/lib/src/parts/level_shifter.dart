/// A 4-channel bidirectional logic level shifter (the BSS138 module): it
/// joins a 3.3 V side to a 5 V side, one MOSFET per channel, so an I2C
/// bus or a signal crosses between a 3.3 V board and a 5 V part.
library;

import '../electrical/network.dart';
import 'part.dart';

/// Each channel has a 10 kOhm pull-up on each side, to LV and to HV. When
/// either side is pulled low, the MOSFET (or its body diode) pulls the
/// other side low too; when it is let go, both sides return to their own
/// supply. The wiring treats each channel as one I2C line, so a part on
/// the HV side of SDA and SCL is on the board's bus.
class LevelShifterModel extends PartModel {
  LevelShifterModel(super.spec, super.kind);

  static const channels = 4;
  static const pullOhms = 10000.0;

  final List<Driver> _lv = [], _hv = [];
  final List<bool> _drivingLv = List.filled(channels, false);
  final List<bool> _drivingHv = List.filled(channels, false);

  @override
  void addElements() {
    for (var i = 1; i <= channels; i++) {
      element(Resistor('$id.lv$i', net('lv'), net('lv$i'), pullOhms));
      element(Resistor('$id.hv$i', net('hv'), net('hv$i'), pullOhms));
      _lv.add(driver('lv$i'));
      _hv.add(driver('hv$i'));
    }
  }

  bool get _supplied {
    final lv = net('lv'), hv = net('hv');
    return lv.voltage > 1.5 && hv.voltage >= lv.voltage - 0.1;
  }

  @override
  void start() {
    for (var i = 0; i < channels; i++) {
      final c = i;
      net('lv${c + 1}')
          .listen((n) => _side(c, low: n.level == false, lvSide: true));
      net('hv${c + 1}')
          .listen((n) => _side(c, low: n.level == false, lvSide: false));
    }
  }

  void _side(int c, {required bool low, required bool lvSide}) {
    // Changes go through the clock, a nanosecond on, so no drive changes
    // inside the solve that reported the level.
    ctx.clock.after(1, () {
      if (!_supplied) return;
      final own = lvSide ? _drivingLv : _drivingHv;
      final other = lvSide ? _drivingHv : _drivingLv;
      final otherDriver = lvSide ? _hv[c] : _lv[c];
      if (own[c]) return;
      if (low && !other[c]) {
        other[c] = true;
        otherDriver.set(0, 10);
        changed();
      } else if (!low && other[c]) {
        other[c] = false;
        otherDriver.release();
        changed();
      }
    });
  }

  @override
  Map<String, Object?> get state => {
    for (var i = 0; i < channels; i++)
      'ch${i + 1}': net('lv${i + 1}').level == false ? 'low' : 'high',
    'supplied': _supplied,
  };
}

final levelShifterKind = PartKind(
  id: 'level_shifter',
  name: 'Logic level shifter (4 channel)',
  short: 'Level shifter',
  pins: [
    const PinDef('lv', PinRole.power, aliases: ['3v3', 'lv+']),
    const PinDef('hv', PinRole.power, aliases: ['5v', 'hv+']),
    const PinDef('gnd', PinRole.ground),
    for (var i = 1; i <= LevelShifterModel.channels; i++) ...[
      PinDef('lv$i', PinRole.passive, aliases: ['l$i'], optional: true),
      PinDef('hv$i', PinRole.passive, aliases: ['h$i'], optional: true),
    ],
  ],
  help: 'Joins a 3.3 V side to a 5 V side, four channels, both ways, so a 3.3 V board can talk I2C to a 5 V module.',
  create: LevelShifterModel.new,
);
