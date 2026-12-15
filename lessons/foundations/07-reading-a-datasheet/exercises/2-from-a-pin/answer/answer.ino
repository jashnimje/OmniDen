// Foundations 07, exercise 2: the blue LED from pin 9.
//
// Wiring:
//   pin 9 -> 220 Ohm resistor -> blue LED long leg; LED short leg -> GND
//
// The pin drops about 0.2 V inside the chip at this current, so this is a little
// under the 8.6 mA from 5V: about 8 mA, well inside the pin's 20 mA rating.

const int LED_PIN = 9;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  digitalWrite(LED_PIN, HIGH);
}

void loop() {
}
