// ESP32-C3 lesson 04, exercise 2: use the BOOT button.
//
// Wiring:
//   IO10 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//   The board's BOOT button joins IO9 to GND.
//
// IO9 is a strapping pin: held low at start-up it makes the chip wait for
// a new program. After start-up it reads like any other pin.

const int LED_PIN = 10;
const int BOOT_PIN = 9;
const unsigned long DEBOUNCE_MS = 30;

bool ledOn = false;
int lastReading = HIGH;

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  pinMode(BOOT_PIN, INPUT_PULLUP);
}

void loop() {
  int reading = digitalRead(BOOT_PIN);
  if (reading == LOW && lastReading == HIGH) {
    ledOn = !ledOn;
    digitalWrite(LED_PIN, ledOn ? HIGH : LOW);
    Serial.println(ledOn ? "LED on" : "LED off");
  }
  lastReading = reading;
  delay(DEBOUNCE_MS);
}
