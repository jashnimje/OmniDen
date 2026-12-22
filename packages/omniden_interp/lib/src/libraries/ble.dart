import 'dart:typed_data';

import '../errors.dart';
import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';
import 'network.dart';

/// Bluetooth LE on the ESP32 core, over [SimBle]: the board advertises (a
/// beacon's frame or its own name and services) and serves a GATT server
/// of services and characteristics to a simulated phone.
///
/// The library hands out pointers (`BLEServer *`), so each model object
/// is boxed in a one-element list that a pointer points into. Server and
/// characteristic callbacks are a sketch class deriving from
/// `BLEServerCallbacks` or `BLECharacteristicCallbacks`; the phone's
/// connects and writes run its methods as the BLE task would, between the
/// sketch's own statements.

/// A UUID as the library keeps it: 16 bytes, least significant first.
class BleUuid {
  BleUuid(this.native);

  /// A 16- or 32-bit UUID on the Bluetooth base UUID.
  factory BleUuid.short(int v) {
    final b = List<int>.of(_base);
    b[12] = v & 0xFF;
    b[13] = (v >> 8) & 0xFF;
    b[14] = (v >> 16) & 0xFF;
    b[15] = (v >> 24) & 0xFF;
    return BleUuid(b);
  }

  /// From its text: `180f`, `0000180f`, or the full 36 characters.
  factory BleUuid.parse(String text) {
    final hex = text.replaceAll('-', '');
    if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(hex)) {
      return BleUuid(List.filled(16, 0));
    }
    if (hex.length <= 8) return BleUuid.short(int.parse(hex, radix: 16));
    final bytes = [
      for (var i = 0; i + 1 < hex.length && i < 32; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];
    while (bytes.length < 16) {
      bytes.add(0);
    }
    return BleUuid(bytes.reversed.toList());
  }

  /// The base UUID 00000000-0000-1000-8000-00805f9b34fb, least significant
  /// byte first.
  static const _base = [
    0xFB, 0x34, 0x9B, 0x5F, 0x80, 0x00, 0x00, 0x80, //
    0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  ];

  final List<int> native;

  @override
  String toString() {
    String h(int i) => native[i].toRadixString(16).padLeft(2, '0');
    final b = [for (var i = 15; i >= 0; i--) h(i)].join();
    return '${b.substring(0, 8)}-${b.substring(8, 12)}-${b.substring(12, 16)}-'
        '${b.substring(16, 20)}-${b.substring(20)}';
  }
}

class _BleState {
  _BleState(this.m);
  final Machine m;
  bool initialized = false;
  String name = '';
  final advertising = _Advertising();
  _Server? server;
  final List<_Characteristic> characteristics = [];
  bool polling = false;

  SimBle get ble => m.hal.network.ble;
}

_BleState _state(Machine m) =>
    m.libraryState.putIfAbsent(_BleState, () => _BleState(m)) as _BleState;

class _Server {
  _Server(this.st);
  final _BleState st;
  final List<_Service> services = [];

  /// The sketch's callbacks object and its onConnect and onDisconnect.
  Object? callbacks;
  CompiledFunction? onConnect;
  CompiledFunction? onDisconnect;
}

class _Service {
  _Service(this.st, this.uuid);
  final _BleState st;
  final BleUuid uuid;
  bool started = false;
}

class _Characteristic {
  _Characteristic(this.service, this.uuid, this.properties);
  final _Service service;
  final BleUuid uuid;
  final int properties;
  Object? callbacks;
  CompiledFunction? onWrite;

  SimBle get ble => service.st.ble;
  String get s => service.uuid.toString();
  String get c => uuid.toString();
  List<int> get value => ble.value(s, c);
  set value(List<int> v) => ble.setValue(s, c, v);
}

class _Advertising {
  final List<BleUuid> services = [];
  _AdvertData? data;
}

class _AdvertData {
  String? name;
  int flags = 0;
  List<int>? manufacturer;
  final List<BleUuid> services = [];
}

class _Beacon {
  int manufacturerId = 0x004C;
  List<int> uuid = List.filled(16, 0);
  int major = 0, minor = 0, power = 0;

  /// The 25 bytes `getData` returns: the company id as stored, the beacon
  /// type and length, the UUID, major and minor high byte first, and the
  /// power at one metre.
  List<int> get bytes => [
    manufacturerId & 0xFF,
    manufacturerId >> 8,
    0x02,
    0x15,
    ...uuid,
    major >> 8,
    major & 0xFF,
    minor >> 8,
    minor & 0xFF,
    power & 0xFF,
  ];
}

int _swap16(int v) => ((v & 0xFF) << 8) | ((v >> 8) & 0xFF);

Ptr _box(Object o) => Ptr([o], 0);

/// The object a pointer or a reference argument names.
Object? _unbox(Object? v) => v is Ptr ? v.read(null) : v;

/// A UUID argument: a BLEUUID, text or a 16- or 32-bit number.
Ev _uuidArg(CallCtx c, int i) {
  final ty = c.type(i);
  if (ty is NativeType) {
    final v = c.raw(i);
    return (s) => v(s) as BleUuid;
  }
  if (ty is IntType) {
    final v = c.ulong(i);
    return (s) => BleUuid.short(v(s) as int);
  }
  final t = c.text(i);
  return (s) => BleUuid.parse(t(s) as String);
}

/// Text bytes as the library's String carries them.
List<int> _textBytes(String s) => [for (final u in s.codeUnits) u & 0xFF];

void _advertise(_BleState st) {
  final a = st.advertising;
  final d = a.data;
  st.ble.advertise(
    SimBleAdvert(
      name: d == null ? st.name : d.name,
      serviceUuids: [
        for (final u in [...a.services, ...?d?.services]) u.toString(),
      ],
      manufacturerData: d?.manufacturer,
    ),
  );
}

/// Runs the sketch's callbacks for what the phone did since the last
/// look: connects and disconnects, and writes to characteristics.
void _poll(_BleState st) {
  final ble = st.ble;
  final server = st.server;
  if (server != null && server.callbacks != null) {
    for (final connected in ble.takeConnectionEvents()) {
      final fn = connected ? server.onConnect : server.onDisconnect;
      if (fn != null) {
        st.m.interrupt(fn, args: [server.callbacks, _box(server)]);
      }
    }
  }
  if (!st.characteristics.any((c) => c.onWrite != null)) return;
  while (true) {
    final w = ble.nextWrite();
    if (w == null) return;
    for (final ch in st.characteristics) {
      if (ch.s != w.service || ch.c != w.characteristic) continue;
      final fn = ch.onWrite;
      if (fn != null) st.m.interrupt(fn, args: [ch.callbacks, _box(ch)]);
    }
  }
}

void _startPolling(_BleState st) {
  if (st.polling) return;
  st.polling = true;
  st.m.pollers.add(() => _poll(st));
}

/// The user method [name] taking [params] arguments on the class behind
/// the callbacks pointer at argument [i], or null.
CompiledFunction? _callback(CallCtx c, int i, String name, int params) {
  var ty = c.type(i);
  if (ty is PointerType) ty = ty.target;
  if (ty is! StructType) {
    c.error(
      'setCallbacks takes a pointer to a callbacks object, such as new MyCallbacks().',
    );
  }
  return c.compiler.methodOf(ty, name, params);
}

NativeFn _noop() => NativeFn((c) => voidCall(c, (_) {}));

final NativeClass uuidClass = NativeClass(
  'BLEUUID',
  text: (o) => o.toString(),
  construct: (c) {
    c.need(1, 3);
    if (c.n == 3) {
      final p = c.raw(0);
      final n = c.ulong(1);
      final msb = c.boolean(2);
      final loc = c.loc;
      return Bound(uuidClass.type, (s) {
        final bytes = bytesAt(p(s), n(s) as int, loc);
        if (bytes.length != 16) {
          throw RuntimeFault(
            'A BLEUUID made from bytes takes 16 of them.',
            loc,
          );
        }
        return BleUuid(msb(s) == 1 ? bytes.reversed.toList() : bytes);
      });
    }
    final u = _uuidArg(c, 0);
    return Bound(uuidClass.type, (s) => u(s));
  },
  methods: {
    'toString': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.string, (s) => self(s).toString());
    }),
    'equals': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final o = _uuidArg(c, 0);
      return Bound(
        c.t.bool_,
        (s) => self(s).toString() == o(s).toString() ? 1 : 0,
      );
    }),
  },
);

final NativeClass _deviceClass = NativeClass(
  'BLEDevice',
  construct: (c) => c.error(
    'BLEDevice is used through its static calls, such as BLEDevice::init("name").',
  ),
  statics: {
    'init': NativeFn((c) {
      c.need(1);
      final name = c.text(0);
      final m = c.m;
      return voidCall(c, (s) {
        final st = _state(m)
          ..initialized = true
          ..name = name(s) as String;
        st.ble.init(st.name);
      });
    }),
    'deinit': NativeFn((c) {
      c.need(0, 1);
      final m = c.m;
      return voidCall(c, (s) {
        final st = _state(m)..initialized = false;
        st.ble.deinit();
      });
    }),
    'getInitialized': NativeFn((c) {
      final m = c.m;
      return Bound(c.t.bool_, (s) => _state(m).initialized ? 1 : 0);
    }),
    'createServer': NativeFn((c) {
      final m = c.m;
      final loc = c.loc;
      return Bound(PointerType(_serverClass.type), (s) {
        final st = _state(m);
        if (!st.initialized) {
          throw RuntimeFault(
            'BLEDevice::init() must come before createServer().',
            loc,
          );
        }
        return _box(st.server ??= _Server(st));
      });
    }),
    'getAdvertising': NativeFn((c) {
      final m = c.m;
      return Bound(
        PointerType(_advertisingClass.type),
        (s) => _box(_state(m).advertising),
      );
    }),
    'startAdvertising': NativeFn((c) {
      final m = c.m;
      return voidCall(c, (s) => _advertise(_state(m)));
    }),
    'stopAdvertising': NativeFn((c) {
      final m = c.m;
      return voidCall(c, (s) => _state(m).ble.stopAdvertising());
    }),
    'setPower': _noop(),
    'setMTU': NativeFn((c) => Bound(c.t.int_, (_) => 0)),
    'setDeviceName': NativeFn((c) {
      c.need(1);
      final name = c.text(0);
      final m = c.m;
      return voidCall(c, (s) => _state(m).name = name(s) as String);
    }),
  },
);

_Server _srv(Object? o) => _unbox(o) as _Server;

final NativeClass _serverClass = NativeClass(
  'BLEServer',
  construct: (c) => c.error('Make the server with BLEDevice::createServer().'),
  methods: {
    'createService': NativeFn((c) {
      c.need(1, 3);
      final self = c.selfEv;
      final u = _uuidArg(c, 0);
      return Bound(PointerType(_serviceClass.type), (s) {
        final srv = _srv(self(s));
        final svc = _Service(srv.st, u(s) as BleUuid);
        srv.services.add(svc);
        return _box(svc);
      });
    }),
    'setCallbacks': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final cb = c.raw(0);
      final onConnect = _callback(c, 0, 'onConnect', 1);
      final onDisconnect = _callback(c, 0, 'onDisconnect', 1);
      return voidCall(c, (s) {
        final srv = _srv(self(s));
        srv
          ..callbacks = _unbox(cb(s))
          ..onConnect = onConnect
          ..onDisconnect = onDisconnect;
        _startPolling(srv.st);
      });
    }),
    'getConnectedCount': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) => _srv(self(s)).st.ble.connected ? 1 : 0);
    }),
    'startAdvertising': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _advertise(_srv(self(s)).st));
    }),
    'getAdvertising': NativeFn((c) {
      final self = c.selfEv;
      return Bound(
        PointerType(_advertisingClass.type),
        (s) => _box(_srv(self(s)).st.advertising),
      );
    }),
    'advertiseOnDisconnect': _noop(),
  },
);

_Service _svc(Object? o) => _unbox(o) as _Service;

final NativeClass _serviceClass = NativeClass(
  'BLEService',
  construct: (c) =>
      c.error('Make a service with the server\'s createService().'),
  methods: {
    'createCharacteristic': NativeFn((c) {
      c.need(2);
      final self = c.selfEv;
      final u = _uuidArg(c, 0);
      final props = c.ulong(1);
      return Bound(PointerType(characteristicClass.type), (s) {
        final svc = _svc(self(s));
        final p = props(s) as int;
        final ch = _Characteristic(svc, u(s) as BleUuid, p);
        svc.st.characteristics.add(ch);
        svc.st.ble.addCharacteristic(
          ch.s,
          ch.c,
          read: p & 0x01 != 0,
          write: p & 0x22 != 0,
          notify: p & 0x14 != 0,
        );
        return _box(ch);
      });
    }),
    'start': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _svc(self(s)).started = true);
    }),
    'stop': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _svc(self(s)).started = false);
    }),
    'getUUID': NativeFn((c) {
      final self = c.selfEv;
      return Bound(uuidClass.type, (s) => _svc(self(s)).uuid);
    }),
  },
);

_Characteristic _chr(Object? o) => _unbox(o) as _Characteristic;

/// The bytes `setValue` stores for one argument, by its type, as the
/// library's overloads lay them out (little-endian numbers).
Ev _valueBytes(CallCtx c) {
  final ty = c.type(0);
  if (c.n == 2) {
    final p = c.raw(0);
    final n = c.ulong(1);
    final loc = c.loc;
    return (s) => bytesAt(p(s), n(s) as int, loc);
  }
  if (c.isText(0) && ty is! IntType) {
    final t = c.text(0);
    return (s) => _textBytes(t(s) as String);
  }
  if (ty is FloatType) {
    final v = c.dbl(0);
    return (s) {
      final d = ByteData(ty.bits == 32 ? 4 : 8);
      if (ty.bits == 32) {
        d.setFloat32(0, v(s) as double, Endian.little);
      } else {
        d.setFloat64(0, v(s) as double, Endian.little);
      }
      return d.buffer.asUint8List().toList();
    };
  }
  if (ty is IntType) {
    final width = ty.bits >= 32 ? 4 : 2;
    final v = c.long(0);
    return (s) {
      final x = v(s) as int;
      return [for (var k = 0; k < width; k++) (x >> (8 * k)) & 0xFF];
    };
  }
  c.error('setValue takes text, bytes and a length, or a number.');
}

final NativeClass characteristicClass = NativeClass(
  'BLECharacteristic',
  construct: (c) => c.error(
    'Make a characteristic with the service\'s createCharacteristic().',
  ),
  methods: {
    'setValue': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final bytes = _valueBytes(c);
      return voidCall(c, (s) {
        final ch = _chr(self(s));
        ch.service.st.m.sync();
        ch.value = bytes(s) as List<int>;
      });
    }),
    'getValue': NativeFn((c) {
      final self = c.selfEv;
      return Bound(
        c.t.string,
        (s) => String.fromCharCodes(_chr(self(s)).value),
      );
    }),
    'getData': NativeFn((c) {
      final self = c.selfEv;
      final elem = c.t.uchar;
      return Bound(PointerType(elem), (s) {
        final v = _chr(self(s)).value;
        return Ptr([for (final b in v) elem.wrap(b), 0], 0);
      });
    }),
    'getLength': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.sizeT, (s) => _chr(self(s)).value.length);
    }),
    'notify': _sendToPhone,
    'indicate': _sendToPhone,
    'setCallbacks': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final cb = c.raw(0);
      final onWrite = _callback(c, 0, 'onWrite', 1);
      return voidCall(c, (s) {
        final ch = _chr(self(s));
        ch
          ..callbacks = _unbox(cb(s))
          ..onWrite = onWrite;
        _startPolling(ch.service.st);
      });
    }),
    'addDescriptor': _noop(),
    'getUUID': NativeFn((c) {
      final self = c.selfEv;
      return Bound(uuidClass.type, (s) => _chr(self(s)).uuid);
    }),
  },
  constants: const {
    'PROPERTY_READ': 0x01,
    'PROPERTY_WRITE': 0x02,
    'PROPERTY_NOTIFY': 0x04,
    'PROPERTY_BROADCAST': 0x08,
    'PROPERTY_INDICATE': 0x10,
    'PROPERTY_WRITE_NR': 0x20,
  },
);

final _sendToPhone = NativeFn((c) {
  c.need(0, 1);
  final self = c.selfEv;
  return voidCall(c, (s) {
    final ch = _chr(self(s));
    ch.service.st.m.sync();
    ch.ble.setValue(ch.s, ch.c, ch.value, notify: true);
  });
});

final NativeClass _descriptorClass = NativeClass(
  'BLE2902',
  construct: (c) => Bound(_descriptorClass.type, (_) => Object()),
  methods: {'setNotifications': _noop(), 'setIndications': _noop()},
);

_Advertising _adv(Object? o) => _unbox(o) as _Advertising;

final NativeClass _advertisingClass = NativeClass(
  'BLEAdvertising',
  construct: (c) => c.error('Use BLEDevice::getAdvertising().'),
  methods: {
    'addServiceUUID': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final u = _uuidArg(c, 0);
      return voidCall(c, (s) => _adv(self(s)).services.add(u(s) as BleUuid));
    }),
    'setAdvertisementData': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final d = c.raw(0);
      return voidCall(
        c,
        (s) => _adv(self(s)).data = _unbox(d(s)) as _AdvertData,
      );
    }),
    'setScanResponseData': _noop(),
    'setScanResponse': _noop(),
    'setMinPreferred': _noop(),
    'setMaxPreferred': _noop(),
    'setMinInterval': _noop(),
    'setMaxInterval': _noop(),
    'setAppearance': _noop(),
    'setAdvertisementType': _noop(),
    'reset': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) {
        final a = _adv(self(s));
        a.services.clear();
        a.data = null;
      });
    }),
    'start': NativeFn((c) {
      c.need(0, 1);
      final m = c.m;
      return voidCall(c, (s) => _advertise(_state(m)));
    }),
    'stop': NativeFn((c) {
      final m = c.m;
      return voidCall(c, (s) => _state(m).ble.stopAdvertising());
    }),
  },
);

_AdvertData _ad(Object? o) => _unbox(o) as _AdvertData;

final NativeClass _advertDataClass = NativeClass(
  'BLEAdvertisementData',
  construct: (c) => Bound(_advertDataClass.type, (_) => _AdvertData()),
  methods: {
    'setFlags': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final f = c.u8(0);
      return voidCall(c, (s) => _ad(self(s)).flags = f(s) as int);
    }),
    'setManufacturerData': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final t = c.text(0);
      return voidCall(
        c,
        (s) => _ad(self(s)).manufacturer = _textBytes(t(s) as String),
      );
    }),
    'setName': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final t = c.text(0);
      return voidCall(c, (s) => _ad(self(s)).name = t(s) as String);
    }),
    'setShortName': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final t = c.text(0);
      return voidCall(c, (s) => _ad(self(s)).name = t(s) as String);
    }),
    'setCompleteServices': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final u = _uuidArg(c, 0);
      return voidCall(c, (s) => _ad(self(s)).services.add(u(s) as BleUuid));
    }),
    'setPartialServices': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final u = _uuidArg(c, 0);
      return voidCall(c, (s) => _ad(self(s)).services.add(u(s) as BleUuid));
    }),
    'setAppearance': _noop(),
    'addData': _noop(),
  },
);

_Beacon _bc(Object? o) => _unbox(o) as _Beacon;

NativeFn _beaconSet(
  void Function(_Beacon b, int v) set, {
  bool signed = false,
}) => NativeFn((c) {
  c.need(1);
  final self = c.selfEv;
  final v = signed ? c.int_(0) : c.u16(0);
  return voidCall(c, (s) => set(_bc(self(s)), v(s) as int));
});

final NativeClass _beaconClass = NativeClass(
  'BLEBeacon',
  construct: (c) => Bound(_beaconClass.type, (_) => _Beacon()),
  methods: {
    'setManufacturerId': _beaconSet((b, v) => b.manufacturerId = _swap16(v)),
    'setMajor': _beaconSet((b, v) => b.major = v),
    'setMinor': _beaconSet((b, v) => b.minor = v),
    'setSignalPower': _beaconSet((b, v) => b.power = v, signed: true),
    'setProximityUUID': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final u = _uuidArg(c, 0);
      return voidCall(
        c,
        (s) => _bc(self(s)).uuid = List.of((u(s) as BleUuid).native),
      );
    }),
    'getData': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.string, (s) => String.fromCharCodes(_bc(self(s)).bytes));
    }),
    'getMajor': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.ushort, (s) => _swap16(_bc(self(s)).major));
    }),
    'getMinor': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.ushort, (s) => _swap16(_bc(self(s)).minor));
    }),
    'getManufacturerId': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.ushort, (s) => _bc(self(s)).manufacturerId);
    }),
  },
);

/// The callback base classes: a sketch class derives from one and writes
/// the methods it wants.
NativeClass _callbacksBase(String name) =>
    NativeClass(name, construct: (c) => Bound(c.t.void_, (_) => Object()));

final bleLibrary = Library(
  name: 'BLE',
  headers: const [
    'BLEDevice.h',
    'BLEServer.h',
    'BLEUtils.h',
    'BLE2902.h',
    'BLEBeacon.h',
    'BLEAdvertising.h',
    'BLEAdvertisedDevice.h',
    'BLEUUID.h',
  ],
  classes: [
    _deviceClass,
    _serverClass,
    _serviceClass,
    characteristicClass,
    _descriptorClass,
    _advertisingClass,
    _advertDataClass,
    _beaconClass,
    uuidClass,
    _callbacksBase('BLEServerCallbacks'),
    _callbacksBase('BLECharacteristicCallbacks'),
  ],
);
