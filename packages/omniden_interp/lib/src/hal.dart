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
}
