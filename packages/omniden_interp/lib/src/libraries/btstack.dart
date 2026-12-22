/// The Pico W core's BTstackLib: the `BTstack` object's set-up and
/// advertising, and its iBeacon advert, on the simulated Bluetooth LE
/// radio.
///
/// API from
/// https://github.com/earlephilhower/arduino-pico/blob/master/libraries/BTstackLib/src/BTstackLib.h
library;

import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';

class BtUuid {
  BtUuid(this.bytes);
  final List<int> bytes;

  /// `UUID("8F3B6A2E-5C1D-...")`: the hex digits in order, dashes skipped.
  static BtUuid parse(String text) {
    final hex = text.replaceAll('-', '');
    final out = <int>[];
    for (var i = 0; i + 1 < hex.length && out.length < 16; i += 2) {
      out.add(int.tryParse(hex.substring(i, i + 2), radix: 16) ?? 0);
    }
    while (out.length < 16) {
      out.add(0);
    }
    return BtUuid(out);
  }
}

class BtStackModel {
  BtStackModel(this.m);
  final Machine m;
  String name = '';
  SimBleAdvert? advert;

  SimBle get _ble => m.hal.network.ble;

  void setup(String name) {
    this.name = name;
    _ble.init(name);
  }

  /// iBeaconConfigure: Apple's company id, the beacon type and length, the
  /// UUID, then the major and minor high byte first and the power.
  void beacon(BtUuid uuid, int major, int minor, int power) =>
      advert = SimBleAdvert(
        name: name.isEmpty ? null : name,
        manufacturerData: [
          0x4C, 0x00, 0x02, 0x15, ...uuid.bytes, //
          major >> 8 & 0xFF, major & 0xFF, minor >> 8 & 0xFF, minor & 0xFF,
          power & 0xFF,
        ],
        connectable: false,
      );

  void start() => _ble.advertise(advert ?? SimBleAdvert(name: name));
}

BtStackModel _bt(Object? o) => o as BtStackModel;

final _uuidClass = NativeClass(
  'UUID',
  construct: (c) {
    c.need(0, 1);
    if (c.n == 0) return Bound(c.t.void_, (_) => BtUuid(List.filled(16, 0)));
    if (c.isText(0)) {
      final t = c.text(0);
      return Bound(c.t.void_, (s) => BtUuid.parse(t(s) as String));
    }
    final p = c.raw(0);
    return Bound(c.t.void_, (s) {
      final ptr = p(s) as Ptr;
      return BtUuid([
        for (var i = 0; i < 16; i++) (ptr.plus(i).read(null) as int) & 0xFF,
      ]);
    });
  },
);

final _managerClass = NativeClass(
  'BTstackManager',
  construct: (c) => c.error('Use the BTstack object.'),
  methods: {
    'setup': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      final name = c.n > 0 ? c.text(0) : (_) => '';
      return voidCall(c, (s) => _bt(self(s)).setup(name(s) as String));
    }),
    'loop': NativeFn((c) => voidCall(c, (_) {})),
    'iBeaconConfigure': NativeFn((c) {
      c.need(3, 4);
      final self = c.selfEv;
      final uuid = c.raw(0);
      final major = c.u16(1), minor = c.u16(2);
      final power = c.n > 3 ? c.u8(3) : (_) => 0xC6;
      return voidCall(
        c,
        (s) => _bt(self(s)).beacon(
          nativeArg<BtUuid>(uuid(s)),
          major(s) as int,
          minor(s) as int,
          power(s) as int,
        ),
      );
    }),
    'startAdvertising': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _bt(self(s)).start());
    }),
    'stopAdvertising': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(
        c,
        (s) => _bt(self(s)).m.hal.network.ble.stopAdvertising(),
      );
    }),
  },
);

final btstackLibrary = Library(
  name: 'BTstackLib',
  headers: const ['BTstackLib.h'],
  classes: [_uuidClass, _managerClass],
  objects: {'BTstack': ('BTstackManager', BtStackModel.new)},
);
