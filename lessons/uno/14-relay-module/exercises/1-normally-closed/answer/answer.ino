// Lesson 14, exercise 1: the LED sits on the normally closed contact, so it
// lights while the relay is off.
//
// Wiring:
//   module VCC -> 5V, module GND -> GND, module IN1 -> pin 7
//   relay COM -> 5V
//   relay NC -> 1 kOhm resistor -> LED long leg; LED short leg -> GND

const int RELAY_PIN = 7;
const int RELAY_ON = LOW;
const int RELAY_OFF = HIGH;
const unsigned long HOLD_MS = 1000;

void setup() {
  digitalWrite(RELAY_PIN, RELAY_OFF);
  pinMode(RELAY_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Relay test.");
}

void loop() {
  // NC is joined to COM while the coil is off, so off is when the LED lights.
  digitalWrite(RELAY_PIN, RELAY_OFF);
  Serial.println("LED on");
  delay(HOLD_MS);
  digitalWrite(RELAY_PIN, RELAY_ON);
  Serial.println("LED off");
  delay(HOLD_MS);
}
