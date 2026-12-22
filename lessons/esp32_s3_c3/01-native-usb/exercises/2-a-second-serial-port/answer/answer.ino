// ESP32-S3 and C3 lesson 01, exercise 2: a second serial port on any pins.
//
// Wiring:
//   HC-05 VCC -> 5V, GND -> GND, TXD -> GPIO 18, RXD -> GPIO 17
//   GPIO 4 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// The S3 gives 3.3 V on its pins, which the HC-05's RXD takes as it is:
// no divider, unlike on the Uno.

const int LED_PIN = 4;
const int BT_RX_PIN = 18;
const int BT_TX_PIN = 17;
const unsigned long BT_BAUD = 9600;
const unsigned long WAIT_FOR_PORT_MS = 3000;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(115200);
  unsigned long started = millis();
  while (!Serial && millis() - started < WAIT_FOR_PORT_MS) {
    delay(10);
  }
  Serial1.begin(BT_BAUD, SERIAL_8N1, BT_RX_PIN, BT_TX_PIN);
  Serial.println("Waiting for the phone");
}

void loop() {
  if (Serial1.available()) {
    String line = Serial1.readStringUntil('\n');
    line.trim();
    Serial.print("Phone: ");
    Serial.println(line);
  }
}
