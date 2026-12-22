// ESP32 lesson 01, exercise 1: read a 5 V sensor safely.
//
// Wiring:
//   HC-SR04 VCC -> 5V, GND -> GND, TRIG -> IO19
//   HC-SR04 ECHO -> 1 kOhm -> IO35, and IO35 -> 2 kOhm -> GND
//   The divider turns the echo's 5 V into 5 x 2 / 3 = 3.33 V.

const int TRIG_PIN = 19;
const int ECHO_PIN = 35;
const unsigned long ECHO_TIMEOUT_US = 30000;
const unsigned long US_PER_CM = 58;

void setup() {
  Serial.begin(115200);
  pinMode(TRIG_PIN, OUTPUT);
  pinMode(ECHO_PIN, INPUT);
}

void loop() {
  digitalWrite(TRIG_PIN, LOW);
  delayMicroseconds(2);
  digitalWrite(TRIG_PIN, HIGH);
  delayMicroseconds(10);
  digitalWrite(TRIG_PIN, LOW);
  unsigned long echoUs = pulseIn(ECHO_PIN, HIGH, ECHO_TIMEOUT_US);
  Serial.printf("cm: %lu\n", echoUs / US_PER_CM);
  delay(200);
}
