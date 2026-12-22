/// The pin modes a sketch can set, whatever number its core gives them.
enum PinMode { input, output, inputPullup, inputPulldown }

/// The pin changes an interrupt handler can wait for.
enum InterruptMode { rising, falling, change, low, high }

/// The hardware a running sketch talks to. The simulator provides one, and
/// tests use the in-memory fake in `package:omniden_interp/testing.dart`.
///
/// Time belongs to the HAL. The interpreter reads [micros] and moves time
/// forward with [advance], both for the time its own statements take and
/// for waits such as `delay`. Parts change pins and fire interrupts from
/// inside [advance], at the simulated time they happen.
abstract class BoardHal {
  /// Simulated time since power-on, in microseconds. It never wraps; the
  /// interpreter wraps it to 32 bits for `micros()` and `millis()`.
  int get micros;

  /// Moves simulated time forward by [us] microseconds.
  void advance(int us);

  void pinMode(int pin, PinMode mode);
  void digitalWrite(int pin, bool high);
  bool digitalRead(int pin);

  /// A reading in 0 to `(1 << bits) - 1`, where [bits] is the resolution the
  /// sketch asked for.
  int analogRead(int pin, int bits);

  /// A PWM duty from 0 to `range`, usually 255.
  void analogWrite(int pin, int duty, int range);

  void serialBegin(int port, int baud);
  void serialWrite(int port, int byte);

  /// How many received bytes wait to be read.
  int serialAvailable(int port);

  /// The next received byte, or -1 when there is none.
  int serialRead(int port);

  /// The next received byte without taking it, or -1.
  int serialPeek(int port);

  /// A square wave of [frequency] Hz. A [durationMs] of 0 plays until
  /// [noTone].
  void tone(int pin, int frequency, int durationMs);
  void noTone(int pin);

  /// Calls [handler] from inside [advance] each time [pin] changes the way
  /// [mode] says.
  void attachInterrupt(int pin, InterruptMode mode, void Function() handler);
  void detachInterrupt(int pin);

  /// One I2C write to [address]. Returns the `Wire.endTransmission` status:
  /// 0 for success, 2 when nothing answered at the address, 3 when the data
  /// was refused.
  int i2cWrite(int address, List<int> bytes, {bool stop = true});

  /// One I2C read of up to [count] bytes. Empty when nothing answered.
  List<int> i2cRead(int address, int count, {bool stop = true});

  /// One SPI byte out, the byte that came back in.
  int spiTransfer(int byte);

  /// The bus settings `SPI.beginTransaction` asks for: the clock in Hz,
  /// the bit order and the mode, 0 to 3. Bytes after it are clocked so.
  void spiSettings(int clockHz, {required bool msbFirst, required int mode});

  int eepromRead(int address);
  void eepromWrite(int address, int value);

  /// A repeating pulse on [pin]: high for [highUs] in every [periodUs]. This
  /// is what the Servo library makes. A [periodUs] of 0 stops it.
  void pulseTrain(int pin, int highUs, int periodUs);

  /// The colour bytes a WS2812 strip on [pin] receives, in wire order.
  void ledStripWrite(int pin, List<int> bytes);

  /// The five bytes a DHT sensor on [pin] sends after a start pulse, or null
  /// when nothing answers.
  List<int>? dhtRead(int pin);

  /// The simulated network for Wi-Fi, HTTP and MQTT.
  SimNetwork get network;

  // ------------------------------------------------- the 32-bit boards

  /// The pins a serial port uses: SoftwareSerial's (port 10 and up, in the
  /// order the sketch makes them), or a hardware port the sketch moved, as
  /// `Serial2.begin(9600, SERIAL_8N1, 16, 17)` does. -1 keeps the board's
  /// own pin.
  void serialPins(int port, int rx, int tx);

  /// LEDC PWM on the ESP32 family: [pin] high for [duty] of every
  /// `1 << bits` counts, [frequency] times a second. A [frequency] of 0
  /// stops it and leaves the pin low.
  void ledcWrite(int pin, int frequency, int bits, int duty);

  /// The ESP32's 8-bit DAC on [pin] (GPIO 25 or 26): 0 to 255 gives 0 V to
  /// about 3.3 V.
  void dacWrite(int pin, int value);

  /// The raw capacitive touch reading on [pin], as `touchRead` returns it:
  /// on the ESP32 it falls when a finger is on the pad, on the S3 it rises.
  int touchRead(int pin);

  /// The ADC attenuation on [pin], or on every pin when [pin] is -1, as an
  /// [AdcAttenuation] code. It sets the input range `analogRead` covers.
  void analogSetAttenuation(int pin, int attenuation);

  /// The voltage on [pin] as the board's calibrated ADC reads it, in
  /// millivolts, at the pin's attenuation.
  int analogReadMilliVolts(int pin);

  /// The flash key-value store behind Preferences (and the ESP8266's and
  /// Pico's EEPROM emulation keeps its own [eepromRead]). It survives a
  /// reset and a deep sleep.
  NvStore get nvs;

  /// Deep sleep: the board stops, and starts again from setup() when one of
  /// [wake]'s sources fires. Only RTC memory survives, which the owner of
  /// the run carries into the next one.
  void deepSleep(SleepWake wake);

  /// Why the board last started, a [WakeCause] code.
  int get wakeCause;

  /// `ESP.restart()`: the board starts again from setup() at once.
  void restart();
}

/// The ESP32's ADC attenuation codes, `adc_attenuation_t` in its core.
abstract final class AdcAttenuation {
  static const db0 = 0;
  static const db2_5 = 1;
  static const db6 = 2;
  static const db11 = 3;
}

/// Why an ESP32 woke, `esp_sleep_wakeup_cause_t`.
abstract final class WakeCause {
  static const undefined = 0;
  static const ext0 = 2;
  static const ext1 = 3;
  static const timer = 4;
  static const touchpad = 5;
  static const gpio = 7;
}

/// The wake sources a sketch enabled before going to deep sleep.
class SleepWake {
  SleepWake({
    this.timerUs,
    this.ext0Pin,
    this.ext0Level = true,
    this.ext1Mask = 0,
    this.ext1AnyHigh = true,
    this.touchPins = const {},
  });

  /// Wake after this many microseconds, or null for no timer.
  final int? timerUs;

  /// Wake when this pin reads [ext0Level].
  final int? ext0Pin;
  final bool ext0Level;

  /// Wake when any pin in this mask is high ([ext1AnyHigh]), or when all
  /// are low.
  final int ext1Mask;
  final bool ext1AnyHigh;

  /// Wake when a touch pin's reading crosses its threshold, by pin.
  final Map<int, int> touchPins;

  bool get never =>
      timerUs == null && ext0Pin == null && ext1Mask == 0 && touchPins.isEmpty;
}

/// One value in the flash store, with the type it was written as. The
/// Preferences library refuses to read a value back as another type.
class NvValue {
  const NvValue(this.type, this.value);

  /// `i8`, `u8`, `i16`, `u16`, `i32`, `u32`, `i64`, `u64`, `float`,
  /// `double`, `bool`, `str` or `blob`.
  final String type;

  /// An int, a double, a bool, a String or a `List<int>` of bytes.
  final Object value;
}

/// Flash key-value storage in namespaces, as the ESP32's NVS keeps it.
class NvStore {
  final Map<String, Map<String, NvValue>> _spaces = {};

  /// Every namespace with its keys, for the app and tests.
  Map<String, Map<String, NvValue>> get spaces => _spaces;

  NvValue? read(String space, String key) => _spaces[space]?[key];

  void write(String space, String key, NvValue value) =>
      (_spaces[space] ??= {})[key] = value;

  bool remove(String space, String key) => _spaces[space]?.remove(key) != null;

  void clear(String space) => _spaces[space]?.clear();

  int count(String space) => _spaces[space]?.length ?? 0;
}

/// The Wi-Fi status codes, as the WiFi library numbers them.
abstract final class WifiStatus {
  static const idle = 0;
  static const noSsid = 1;
  static const connected = 3;
  static const connectFailed = 4;
  static const connectionLost = 5;
  static const disconnected = 6;
}

class SimHttpResponse {
  const SimHttpResponse(this.status, [this.body = '']);

  /// The HTTP status, or a negative HTTPClient error such as -1 for a
  /// refused connection.
  final int status;
  final String body;
}

class SimMqttMessage {
  const SimMqttMessage(this.topic, this.payload);

  final String topic;
  final List<int> payload;
}

/// The network a simulated board sees. The simulator implements it later;
/// `FakeNetwork` in the testing library is an in-memory version.
abstract class SimNetwork {
  /// Starts joining [ssid]. [nowMs] is the simulated time.
  void wifiBegin(String ssid, String password, int nowMs);
  void wifiDisconnect();

  /// One of the [WifiStatus] codes at simulated time [nowMs].
  int wifiStatus(int nowMs);

  String get localIp;
  String get macAddress;
  int get rssi;
  String get ssid;

  /// The network the board's Wi-Fi remembers from an earlier run, as
  /// (ssid, password), or null when it remembers none. `WiFi.begin()` with
  /// no name joins it, and so does WiFiManager's autoConnect. A join that
  /// succeeds makes the joined network the remembered one, as the ESP32
  /// keeps its last network in flash.
  (String, String)? get savedNetwork;

  /// Forgets the remembered network, as `WiFi.disconnect(true, true)` and
  /// WiFiManager's resetSettings do.
  void forgetSavedNetwork();

  SimHttpResponse httpRequest(
    String method,
    String url, {
    Map<String, String> headers = const {},
    String? body,
  });

  /// Opens an MQTT session. Returns false when the broker refuses.
  bool mqttConnect(
    String host,
    int port,
    String clientId, {
    String? user,
    String? password,
  });
  void mqttDisconnect();
  bool get mqttConnected;

  /// The PubSubClient state code: 0 when connected, negative for network
  /// failures, positive for broker refusals.
  int get mqttState;
  bool mqttPublish(String topic, List<int> payload, {bool retained = false});
  bool mqttSubscribe(String topic);
  bool mqttUnsubscribe(String topic);

  /// The next message for a subscribed topic, or null.
  SimMqttMessage? mqttNextMessage();

  // ------------------------------------------- access point and scanning

  /// The networks a scan finds.
  List<SimAccessPoint> scan();

  /// Starts the board's own access point. Returns false when it cannot,
  /// such as a password shorter than 8 characters.
  bool softAp(String ssid, String password);
  void softApStop();

  /// The board's address on its own access point, `192.168.4.1`, or
  /// `0.0.0.0` when none runs.
  String get softApIp;

  /// How many devices have joined the board's access point.
  int get softApStations;

  /// Answers [host] `.local` with the board's address.
  bool mdnsBegin(String host);
  void mdnsAddService(String service, String protocol, int port);

  // ------------------------------------------------ the board's web server

  /// The sketch's web server listens on [port].
  void serverBegin(int port);
  void serverStop(int port);

  /// The next request a client sent to the board on [port], or null.
  SimHttpRequest? serverNextRequest(int port);

  /// The sketch's answer to request [id].
  void serverRespond(
    int id,
    int status,
    String contentType,
    String body, {
    Map<String, String> headers = const {},
  });

  // ---------------------------------------------------------- TCP client

  /// Opens a connection to [host] on [port]: a handle, or -1 when nothing
  /// answers there.
  int tcpConnect(String host, int port);
  void tcpWrite(int handle, List<int> bytes);

  /// Bytes waiting to be read on [handle].
  int tcpAvailable(int handle);

  /// Up to [max] waiting bytes.
  List<int> tcpRead(int handle, int max);
  bool tcpConnected(int handle);
  void tcpClose(int handle);

  // ------------------------------------------------------- Bluetooth LE

  /// The board's Bluetooth LE radio, with a simulated phone as its peer.
  SimBle get ble;

  // --------------------------------------------------- over-the-air updates

  /// The next sketch a computer on the network sends to the board's update
  /// listener on [port], or null while none waits. Taking it removes it.
  SimOtaUpload? otaUpload(int port);

  /// What happened to an upload: `start`, `progress`, `end` or `error`,
  /// for the network log.
  void otaReport(String event, {int done = 0, int total = 0});
}

/// A new sketch sent over the network to the board's ArduinoOTA listener.
class SimOtaUpload {
  const SimOtaUpload({required this.size, this.password = ''});

  /// The image's size in bytes.
  final int size;

  /// The password the sender gives, checked against the sketch's own.
  final String password;
}

/// A network a scan finds.
class SimAccessPoint {
  const SimAccessPoint(
    this.ssid, {
    this.rssi = -60,
    this.secure = true,
    this.channel = 6,
  });

  final String ssid;
  final int rssi;

  /// Whether it needs a password.
  final bool secure;
  final int channel;
}

/// One request to the board's web server.
class SimHttpRequest {
  SimHttpRequest({
    required this.id,
    required this.method,
    required this.path,
    this.args = const {},
    this.headers = const {},
    this.body = '',
    this.client = '192.168.1.20',
  });

  final int id;

  /// `GET`, `POST`, `PUT`, `PATCH`, `DELETE` or `OPTIONS`.
  final String method;

  /// The path without the query, `/api/status`.
  final String path;

  /// The query arguments, and the form fields of a form POST.
  final Map<String, String> args;
  final Map<String, String> headers;

  /// The body as sent, also kept for a JSON or text POST.
  final String body;

  /// The address of the client.
  final String client;
}

/// What a beacon or a device advertises over Bluetooth LE.
class SimBleAdvert {
  const SimBleAdvert({
    this.name,
    this.serviceUuids = const [],
    this.manufacturerData,
    this.connectable = true,
  });

  final String? name;
  final List<String> serviceUuids;

  /// The manufacturer data bytes, the company id first, as a beacon sends.
  final List<int>? manufacturerData;
  final bool connectable;
}

/// A value a peer wrote to one of the board's characteristics.
class SimBleWrite {
  const SimBleWrite(this.service, this.characteristic, this.value);

  final String service;
  final String characteristic;
  final List<int> value;
}

/// The board's side of Bluetooth LE: advertising, a GATT server of
/// services and characteristics, and the connection to the phone.
abstract class SimBle {
  void init(String deviceName);
  void deinit();

  void advertise(SimBleAdvert advert);
  void stopAdvertising();

  /// Adds a characteristic to [service] on the board's GATT server. UUIDs
  /// are lowercase text, `beb5483e-36e1-4688-b7f5-ea07361b26a8`.
  void addCharacteristic(
    String service,
    String characteristic, {
    bool read = true,
    bool write = false,
    bool notify = false,
  });

  /// Sets a characteristic's value, and sends it to a connected phone
  /// that subscribed when [notify] is true.
  void setValue(
    String service,
    String characteristic,
    List<int> value, {
    bool notify = false,
  });
  List<int> value(String service, String characteristic);

  /// The next value the phone wrote, or null.
  SimBleWrite? nextWrite();

  bool get connected;

  /// Connects and disconnects since the last call, oldest first: true for
  /// a connect, for the library's server callbacks.
  List<bool> takeConnectionEvents();
}
