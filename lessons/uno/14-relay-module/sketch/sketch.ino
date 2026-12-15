// Lesson 14: a relay module clicks an LED on and off.
//
// Wiring:
//   module VCC -> 5V, module GND -> GND, module IN1 -> pin 7
//   relay COM -> 5V
//   relay NO -> 1 kOhm resistor -> LED long leg; LED short leg -> GND

const int RELAY_PIN = 7;
// The module's input is active low: LOW lets current through its
// optocoupler, and that closes the relay.
const int RELAY_ON = LOW;
const int RELAY_OFF = HIGH;
const unsigned long HOLD_MS = 1000;

void setup() {
  // Set the level before the pin becomes an output, so it goes from
  // floating straight to HIGH and is never LOW, not even for a moment.
  digitalWrite(RELAY_PIN, RELAY_OFF);
  pinMode(RELAY_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Relay test.");
}

void loop() {
  digitalWrite(RELAY_PIN, RELAY_ON);
  Serial.println("Relay on");
  delay(HOLD_MS);
  digitalWrite(RELAY_PIN, RELAY_OFF);
  Serial.println("Relay off");
  delay(HOLD_MS);
}
