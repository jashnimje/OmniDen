import 'hal.dart';

/// An in-memory board for tests: pins, a serial port, I2C devices, EEPROM
/// and a network, with events scheduled at simulated times.
class FakeHal implements BoardHal {
  FakeHal({
    int startMicros = 0,
    FakeNetwork? network,
    int eepromSize = 4096,
    NvStore? nvs,
  }) : _now = startMicros,
       network = network ?? FakeNetwork(),
       nvs = nvs ?? NvStore(),
       eeprom = List.filled(eepromSize, 0xFF);

  int _now;

  @override
  int get micros => _now;

  @override
  final FakeNetwork network;

  final List<int> eeprom;
  final Map<int, PinMode> modes = {};
  final Map<int, bool> outputs = {};

  /// Levels outside parts drive onto pins, such as a pressed button.
  final Map<int, bool> inputs = {};
  final Map<int, int> analogValues = {};
  final Map<int, (int, int)> pwm = {};

  /// Every digitalWrite, as (time, pin, level).
  final List<(int, int, bool)> writes = [];
  final StringBuffer _serial = StringBuffer();
  final List<int> _rx = [];
  final List<(int, int, int)> tones = [];
  final Map<int, (int, int)> pulses = {};
  final Map<int, List<int>> strips = {};
  final Map<int, List<int>?> dht = {};
  final Map<int, FakeI2cDevice> i2c = {};
  int Function(int byte)? spi;

  /// Pairs of pins joined by a closed switch, such as a pressed key.
  final Set<(int, int)> closed = {};
  final List<_Event> _events = [];
  final Map<int, (InterruptMode, void Function())> _isr = {};
  final Map<int, bool> _lastLevel = {};

  /// Everything the sketch printed, with `\r\n` turned into `\n`.
  String get serialText => _serial.toString().replaceAll('\r\n', '\n');
  String get serialRaw => _serial.toString();

  void clearSerial() => _serial.clear();

  /// Queues text for the sketch to read from Serial.
  void sendSerial(String text) => _rx.addAll(text.codeUnits);

  /// Runs [action] when simulated time reaches [atMicros].
  void at(int atMicros, void Function() action) {
    _events.add(_Event(atMicros, action));
    _events.sort((a, b) => a.time.compareTo(b.time));
  }

  /// Sets the level an outside part drives onto [pin], now.
  void setInput(int pin, bool high) {
    inputs[pin] = high;
    _checkEdge(pin);
  }

  /// Sets the level of [pin] at a simulated time.
  void setInputAt(int atMicros, int pin, bool high) =>
      at(atMicros, () => setInput(pin, high));

  void closeSwitch(int a, int b) {
    closed.add((a, b));
    _checkEdge(a);
    _checkEdge(b);
  }

  void openSwitch(int a, int b) {
    closed.remove((a, b));
    _checkEdge(a);
    _checkEdge(b);
  }

  @override
  void advance(int us) {
    final end = _now + us;
    while (_events.isNotEmpty && _events.first.time <= end) {
      final e = _events.removeAt(0);
      if (e.time > _now) _now = e.time;
      e.action();
    }
    _now = end;
  }

  bool _level(int pin) {
    final mode = modes[pin];
    if (mode == PinMode.output) return outputs[pin] ?? false;
    for (final (a, b) in closed) {
      final other = a == pin ? b : (b == pin ? a : null);
      if (other == null) continue;
      if (other < 0) return false;
      if (modes[other] == PinMode.output) return outputs[other] ?? false;
    }
    final ext = inputs[pin];
    if (ext != null) return ext;
    return mode == PinMode.inputPullup;
  }

  void _checkEdge(int pin) {
    final now = _level(pin);
    final before = _lastLevel[pin] ?? now;
    _lastLevel[pin] = now;
    final isr = _isr[pin];
    if (isr == null || before == now) return;
    final fire = switch (isr.$1) {
      InterruptMode.change => true,
      InterruptMode.rising => now,
      InterruptMode.falling => !now,
      InterruptMode.low => !now,
      InterruptMode.high => now,
    };
    if (fire) isr.$2();
  }

  @override
  void pinMode(int pin, PinMode mode) {
    modes[pin] = mode;
    _checkEdge(pin);
  }

  @override
  void digitalWrite(int pin, bool high) {
    outputs[pin] = high;
    if (modes[pin] != PinMode.output) {
      // Writing HIGH to an input turns its pull-up on, as on AVR.
      if (modes[pin] == PinMode.input || modes[pin] == null) {
        if (high) modes[pin] = PinMode.inputPullup;
      } else if (modes[pin] == PinMode.inputPullup && !high) {
        modes[pin] = PinMode.input;
      }
    }
    writes.add((_now, pin, high));
    _checkEdge(pin);
    for (final (a, b) in closed) {
      if (a == pin) _checkEdge(b);
      if (b == pin) _checkEdge(a);
    }
  }

  @override
  bool digitalRead(int pin) => _level(pin);

  @override
  int analogRead(int pin, int bits) {
    final v = analogValues[pin] ?? 0;
    final max = (1 << bits) - 1;
    return v > max ? max : v;
  }

  @override
  void analogWrite(int pin, int duty, int range) => pwm[pin] = (duty, range);

  @override
  void serialBegin(int port, int baud) {}

  @override
  void serialWrite(int port, int byte) {
    if (port == 0) _serial.writeCharCode(byte);
  }

  @override
  int serialAvailable(int port) => port == 0 ? _rx.length : 0;

  @override
  int serialRead(int port) =>
      port == 0 && _rx.isNotEmpty ? _rx.removeAt(0) : -1;

  @override
  int serialPeek(int port) => port == 0 && _rx.isNotEmpty ? _rx.first : -1;

  @override
  void tone(int pin, int frequency, int durationMs) =>
      tones.add((_now, pin, frequency));

  @override
  void noTone(int pin) => tones.add((_now, pin, 0));

  @override
  void attachInterrupt(int pin, InterruptMode mode, void Function() handler) {
    _isr[pin] = (mode, handler);
    _lastLevel[pin] = _level(pin);
  }

  @override
  void detachInterrupt(int pin) => _isr.remove(pin);

  @override
  int i2cWrite(int address, List<int> bytes, {bool stop = true}) {
    final d = i2c[address];
    if (d == null) return 2;
    return d.write(bytes) ? 0 : 3;
  }

  @override
  List<int> i2cRead(int address, int count, {bool stop = true}) =>
      i2c[address]?.read(count) ?? const [];

  @override
  int spiTransfer(int byte) => spi?.call(byte) ?? 0xFF;

  /// The SPI settings the sketch asked for last, as (Hz, MSB first, mode).
  (int, bool, int)? spiClock;

  @override
  void spiSettings(int clockHz, {required bool msbFirst, required int mode}) =>
      spiClock = (clockHz, msbFirst, mode);

  @override
  int eepromRead(int address) => eeprom[address];

  @override
  void eepromWrite(int address, int value) => eeprom[address] = value & 0xFF;

  @override
  void pulseTrain(int pin, int highUs, int periodUs) =>
      pulses[pin] = (highUs, periodUs);

  @override
  void ledStripWrite(int pin, List<int> bytes) => strips[pin] = List.of(bytes);

  @override
  List<int>? dhtRead(int pin) => dht[pin];

  /// The pins each serial port was given, by port.
  final Map<int, (int, int)> serialPinsOf = {};

  /// The last LEDC setting of each pin, as (frequency, bits, duty).
  final Map<int, (int, int, int)> ledc = {};
  final Map<int, int> dac = {};

  /// The touch reading of each pin; 0 when not set.
  final Map<int, int> touchValues = {};

  /// The attenuation of each pin, -1 for the setting of every pin.
  final Map<int, int> attenuation = {};

  /// Millivolts by pin. A pin with none set reads its [analogValues] as
  /// 12 bits of 3.3 V.
  final Map<int, int> millivolts = {};

  /// Every deep sleep the sketch started, in order.
  final List<SleepWake> sleeps = [];
  int restarts = 0;

  @override
  final NvStore nvs;

  @override
  int wakeCause = WakeCause.undefined;

  @override
  void serialPins(int port, int rx, int tx) => serialPinsOf[port] = (rx, tx);

  @override
  void ledcWrite(int pin, int frequency, int bits, int duty) =>
      ledc[pin] = (frequency, bits, duty);

  @override
  void dacWrite(int pin, int value) => dac[pin] = value;

  @override
  int touchRead(int pin) => touchValues[pin] ?? 0;

  @override
  void analogSetAttenuation(int pin, int attenuation) =>
      this.attenuation[pin] = attenuation;

  @override
  int analogReadMilliVolts(int pin) =>
      millivolts[pin] ?? (analogValues[pin] ?? 0) * 3300 ~/ 4095;

  @override
  void deepSleep(SleepWake wake) => sleeps.add(wake);

  @override
  void restart() => restarts++;
}

class _Event {
  _Event(this.time, this.action);
  final int time;
  final void Function() action;
}

/// An I2C device on the fake bus.
abstract class FakeI2cDevice {
  /// Returns false to refuse the data.
  bool write(List<int> bytes);
  List<int> read(int count);
}

/// A 16x2 or 20x4 HD44780 display behind a PCF8574 backpack, decoding the
/// bytes the LiquidCrystal_I2C library sends.
class FakeLcdBackpack implements FakeI2cDevice {
  FakeLcdBackpack({this.cols = 16, this.rows = 2})
    : lines = List.generate(rows, (_) => List.filled(cols, 0x20));

  final int cols;
  final int rows;
  final List<List<int>> lines;
  bool backlight = false;
  int _addr = 0;
  int _last = 0;
  int? _high;
  bool _eightBit = true;

  String line(int r) => String.fromCharCodes(lines[r]);

  @override
  bool write(List<int> bytes) {
    for (final b in bytes) {
      backlight = b & 0x08 != 0;
      // Data is taken on the falling edge of EN.
      if (_last & 0x04 != 0 && b & 0x04 == 0) _nibble(b);
      _last = b;
    }
    return true;
  }

  void _nibble(int b) {
    final rs = b & 0x01 != 0;
    final n = b >> 4;
    if (_eightBit) {
      // Until the 4-bit switch, each nibble write is a whole command.
      if (!rs && n == 0x2) _eightBit = false;
      return;
    }
    if (_high == null) {
      _high = n;
      return;
    }
    final v = (_high! << 4) | n;
    _high = null;
    if (rs) {
      final row = _addr >= 0x40 ? 1 : 0;
      final col = _addr - (row == 1 ? 0x40 : 0);
      if (row < rows && col >= 0 && col < cols) lines[row][col] = v;
      _addr++;
    } else if (v == 0x01) {
      for (final l in lines) {
        l.fillRange(0, cols, 0x20);
      }
      _addr = 0;
    } else if (v == 0x02) {
      _addr = 0;
    } else if (v & 0x80 != 0) {
      _addr = v & 0x7F;
    }
  }

  @override
  List<int> read(int count) => List.filled(count, 0);
}

/// An in-memory network: Wi-Fi that joins after [joinMs], an HTTP table
/// and an MQTT broker that loops messages back to subscribers.
class FakeNetwork implements SimNetwork {
  FakeNetwork({this.joinMs = 1500, this.acceptPassword});

  final int joinMs;

  /// When set, only this password joins.
  final String? acceptPassword;
  int? _joinAt;
  bool _failed = false;

  @override
  String ssid = '';
  @override
  String localIp = '192.168.1.50';
  @override
  String macAddress = '24:6F:28:AA:BB:CC';
  @override
  int rssi = -58;

  final Map<String, SimHttpResponse> http = {};
  final List<(String, String, String?)> requests = [];
  bool brokerUp = true;
  bool _mqtt = false;
  int _mqttState = -1;
  final Set<String> subscriptions = {};
  final List<(String, String, bool)> published = [];
  final List<SimMqttMessage> _inbox = [];

  /// Sends a message to the board as the broker would.
  void deliver(String topic, String payload) {
    if (subscriptions.contains(topic)) {
      _inbox.add(SimMqttMessage(topic, payload.codeUnits));
    }
  }

  @override
  void wifiBegin(String ssid, String password, int nowMs) {
    this.ssid = ssid;
    _password = password;
    _failed = acceptPassword != null && password != acceptPassword;
    _joinAt = nowMs + joinMs;
  }

  @override
  void wifiDisconnect() => _joinAt = null;

  String _password = '';

  @override
  (String, String)? savedNetwork;

  @override
  void forgetSavedNetwork() => savedNetwork = null;

  @override
  int wifiStatus(int nowMs) {
    final at = _joinAt;
    if (at == null) return WifiStatus.disconnected;
    if (nowMs < at) return WifiStatus.disconnected;
    if (_failed) return WifiStatus.connectFailed;
    savedNetwork = (ssid, _password);
    return WifiStatus.connected;
  }

  @override
  SimHttpResponse httpRequest(
    String method,
    String url, {
    Map<String, String> headers = const {},
    String? body,
  }) {
    requests.add((method, url, body));
    return http['$method $url'] ?? http[url] ?? const SimHttpResponse(-1);
  }

  @override
  bool mqttConnect(
    String host,
    int port,
    String clientId, {
    String? user,
    String? password,
  }) {
    _mqtt = brokerUp;
    _mqttState = brokerUp ? 0 : -2;
    return _mqtt;
  }

  @override
  void mqttDisconnect() {
    _mqtt = false;
    _mqttState = -1;
  }

  @override
  bool get mqttConnected => _mqtt;

  @override
  int get mqttState => _mqttState;

  @override
  bool mqttPublish(String topic, List<int> payload, {bool retained = false}) {
    if (!_mqtt) return false;
    published.add((topic, String.fromCharCodes(payload), retained));
    return true;
  }

  @override
  bool mqttSubscribe(String topic) {
    if (!_mqtt) return false;
    subscriptions.add(topic);
    return true;
  }

  @override
  bool mqttUnsubscribe(String topic) => subscriptions.remove(topic);

  @override
  SimMqttMessage? mqttNextMessage() =>
      _inbox.isEmpty ? null : _inbox.removeAt(0);

  /// What a scan finds.
  final List<SimAccessPoint> accessPoints = [];

  @override
  List<SimAccessPoint> scan() => List.of(accessPoints);

  /// The board's own access point, as (ssid, password), when it runs.
  (String, String)? accessPoint;

  @override
  int softApStations = 0;

  @override
  bool softAp(String ssid, String password) {
    if (password.isNotEmpty && password.length < 8) return false;
    accessPoint = (ssid, password);
    return true;
  }

  @override
  void softApStop() => accessPoint = null;

  @override
  String get softApIp => accessPoint == null ? '0.0.0.0' : '192.168.4.1';

  /// The mDNS name the board answers, and the services it named.
  String? mdnsName;
  final List<(String, String, int)> mdnsServices = [];

  @override
  bool mdnsBegin(String host) {
    mdnsName = host;
    return true;
  }

  @override
  void mdnsAddService(String service, String protocol, int port) =>
      mdnsServices.add((service, protocol, port));

  /// The ports the sketch's web server listens on.
  final Set<int> listening = {};
  final Map<int, List<SimHttpRequest>> _requests = {};
  int _nextRequest = 1;

  /// The answers the sketch gave, by request id, as
  /// (status, content type, body, headers).
  final Map<int, (int, String, String, Map<String, String>)> responses = {};

  /// Queues a request for the sketch's server on [port] and returns its id.
  int request(
    String path, {
    int port = 80,
    String method = 'GET',
    Map<String, String> args = const {},
    Map<String, String> headers = const {},
    String body = '',
  }) {
    final id = _nextRequest++;
    (_requests[port] ??= []).add(
      SimHttpRequest(
        id: id,
        method: method,
        path: path,
        args: args,
        headers: headers,
        body: body,
      ),
    );
    return id;
  }

  @override
  void serverBegin(int port) => listening.add(port);

  @override
  void serverStop(int port) => listening.remove(port);

  @override
  SimHttpRequest? serverNextRequest(int port) {
    final q = _requests[port];
    if (!listening.contains(port) || q == null || q.isEmpty) return null;
    return q.removeAt(0);
  }

  @override
  void serverRespond(
    int id,
    int status,
    String contentType,
    String body, {
    Map<String, String> headers = const {},
  }) => responses[id] = (status, contentType, body, Map.of(headers));

  /// TCP servers by `host:port`: each turns what the board sent into what
  /// it answers.
  final Map<String, List<int> Function(List<int> sent)> tcpServers = {};
  final Map<int, _FakeTcp> _tcp = {};
  int _nextTcp = 1;

  @override
  int tcpConnect(String host, int port) {
    final server = tcpServers['$host:$port'];
    if (server == null) return -1;
    final h = _nextTcp++;
    _tcp[h] = _FakeTcp(server);
    return h;
  }

  @override
  void tcpWrite(int handle, List<int> bytes) {
    final t = _tcp[handle];
    if (t == null || !t.open) return;
    t.sent.addAll(bytes);
    t.inbox.addAll(t.server(bytes));
  }

  @override
  int tcpAvailable(int handle) => _tcp[handle]?.inbox.length ?? 0;

  @override
  List<int> tcpRead(int handle, int max) {
    final t = _tcp[handle];
    if (t == null) return const [];
    final n = max < t.inbox.length ? max : t.inbox.length;
    final out = t.inbox.sublist(0, n);
    t.inbox.removeRange(0, n);
    return out;
  }

  @override
  bool tcpConnected(int handle) =>
      (_tcp[handle]?.open ?? false) || tcpAvailable(handle) > 0;

  @override
  void tcpClose(int handle) => _tcp[handle]?.open = false;

  /// Everything the board sent on [handle].
  List<int> tcpSent(int handle) => _tcp[handle]?.sent ?? const [];

  @override
  final FakeBle ble = FakeBle();

  /// Uploads waiting for the board's update listener, by port.
  final Map<int, List<SimOtaUpload>> otaUploads = {};

  /// What the board reported of its uploads, as `start`, `progress 50/100`.
  final List<String> otaEvents = [];

  /// Sends the board a new sketch on [port].
  void sendOta(int port, SimOtaUpload upload) =>
      (otaUploads[port] ??= []).add(upload);

  @override
  SimOtaUpload? otaUpload(int port) {
    final q = otaUploads[port];
    return q == null || q.isEmpty ? null : q.removeAt(0);
  }

  @override
  void otaReport(String event, {int done = 0, int total = 0}) =>
      otaEvents.add(event == 'progress' ? '$event $done/$total' : event);
}

class _FakeTcp {
  _FakeTcp(this.server);
  final List<int> Function(List<int> sent) server;
  final List<int> sent = [];
  final List<int> inbox = [];
  bool open = true;
}

/// An in-memory Bluetooth LE radio with a phone that tests drive.
class FakeBle implements SimBle {
  String? name;
  SimBleAdvert? advert;
  final Map<String, List<int>> values = {};
  final Map<String, (bool, bool, bool)> properties = {};

  /// Values sent to the phone as notifications, as (service/char, value).
  final List<(String, List<int>)> notified = [];
  final List<SimBleWrite> _writes = [];
  final List<bool> _events = [];
  bool _connected = false;

  static String _key(String s, String c) => '$s/$c';

  /// The phone connects or leaves.
  void phoneConnected(bool on) {
    if (on == _connected) return;
    _connected = on;
    _events.add(on);
  }

  /// The phone writes [value] to a characteristic.
  void phoneWrite(String service, String characteristic, List<int> value) {
    values[_key(service, characteristic)] = List.of(value);
    _writes.add(SimBleWrite(service, characteristic, List.of(value)));
  }

  @override
  void init(String deviceName) => name = deviceName;

  @override
  void deinit() {
    name = null;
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
    properties[_key(service, characteristic)] = (read, write, notify);
    values.putIfAbsent(_key(service, characteristic), () => []);
  }

  @override
  void setValue(
    String service,
    String characteristic,
    List<int> value, {
    bool notify = false,
  }) {
    values[_key(service, characteristic)] = List.of(value);
    if (notify && _connected) {
      notified.add((_key(service, characteristic), List.of(value)));
    }
  }

  @override
  List<int> value(String service, String characteristic) =>
      values[_key(service, characteristic)] ?? const [];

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
}
