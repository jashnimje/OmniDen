/// The board's Bluetooth LE radio with a simulated phone as its peer: the
/// phone sees the board's advert, connects, reads, writes and gets
/// notifications.
library;

import 'package:omniden_interp/omniden_interp.dart';

class BlePhone implements SimBle {
  /// The name the board gave its radio, or null before init.
  String? deviceName;

  /// What the board advertises now, or null when it is quiet.
  SimBleAdvert? advert;

  final Map<String, List<int>> _values = {};
  final Map<String, (bool, bool, bool)> _props = {};

  /// Notifications the phone got, oldest first, as (service/char, value).
  final List<(String, List<int>)> notifications = [];
  final List<SimBleWrite> _writes = [];
  final List<bool> _events = [];
  bool _connected = false;

  static String _key(String s, String c) =>
      '${s.toLowerCase()}/${c.toLowerCase()}';

  /// The characteristics on the board's GATT server, as service/char.
  Iterable<String> get characteristics => _props.keys;

  /// The phone connects. False when the board does not advertise as
  /// connectable.
  bool connect() {
    if (_connected) return true;
    final a = advert;
    if (a == null || !a.connectable) return false;
    _connected = true;
    _events.add(true);
    return true;
  }

  void disconnect() {
    if (!_connected) return;
    _connected = false;
    _events.add(false);
  }

  /// The phone writes [value]. False when not connected or the
  /// characteristic does not take writes.
  bool write(String service, String characteristic, List<int> value) {
    final k = _key(service, characteristic);
    if (!_connected || !(_props[k]?.$2 ?? false)) return false;
    _values[k] = List.of(value);
    _writes.add(
      SimBleWrite(service.toLowerCase(), characteristic.toLowerCase(), value),
    );
    return true;
  }

  /// The phone reads a characteristic, or null when it cannot.
  List<int>? read(String service, String characteristic) {
    final k = _key(service, characteristic);
    if (!_connected || !(_props[k]?.$1 ?? false)) return null;
    return _values[k];
  }

  @override
  void init(String deviceName) => this.deviceName = deviceName;

  @override
  void deinit() {
    disconnect();
    deviceName = null;
    advert = null;
  }

  @override
  void advertise(SimBleAdvert advert) => this.advert = advert;

  @override
  void stopAdvertising() => advert = null;

  @override
  void addCharacteristic(
    String service,
    String characteristic, {
    bool read = true,
    bool write = false,
    bool notify = false,
  }) {
    final k = _key(service, characteristic);
    _props[k] = (read, write, notify);
    _values.putIfAbsent(k, () => []);
  }

  @override
  void setValue(
    String service,
    String characteristic,
    List<int> value, {
    bool notify = false,
  }) {
    final k = _key(service, characteristic);
    _values[k] = List.of(value);
    if (notify && _connected) notifications.add((k, List.of(value)));
  }

  @override
  List<int> value(String service, String characteristic) =>
      _values[_key(service, characteristic)] ?? const [];

  @override
  SimBleWrite? nextWrite() => _writes.isEmpty ? null : _writes.removeAt(0);

  @override
  bool get connected => _connected;

  @override
  List<bool> takeConnectionEvents() {
    final out = List.of(_events);
    _events.clear();
    return out;
  }

  Map<String, Object?> get state => {
    'name': deviceName,
    'advertising': advert != null,
    'manufacturer_data': ?advert?.manufacturerData,
    'connected': _connected,
    'characteristics': {
      for (final e in _values.entries) e.key: String.fromCharCodes(e.value),
    },
    // What the phone may do with each: read, write, notify.
    'props': {
      for (final MapEntry(:key, value: (r, w, n)) in _props.entries)
        key: [if (r) 'read', if (w) 'write', if (n) 'notify'],
    },
  };
}
