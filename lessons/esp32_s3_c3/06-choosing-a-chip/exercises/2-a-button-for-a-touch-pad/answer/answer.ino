// ESP32-S3 and C3 lesson 06, exercise 2: a button in place of a touch pad.
//
// Wiring:
//   IO4 -> button -> GND
//   IO10 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// The C3 has no touch pins, so a push button does the pad's job.

const int BUTTON_PIN = 4;
const int LED_PIN = 10;
const unsigned long READ_MS = 20;

bool ledOn = false;
int lastReading = HIGH;

void setup() {
  Serial.begin(115200);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  pinMode(LED_PIN, OUTPUT);
}

void loop() {
  int reading = digitalRead(BUTTON_PIN);
  if (reading == LOW && lastReading == HIGH) {
    ledOn = !ledOn;
    digitalWrite(LED_PIN, ledOn ? HIGH : LOW);
    Serial.println(ledOn ? "LED on" : "LED off");
  }
  lastReading = reading;
  delay(READ_MS);
}
