// Foundations 07, exercise 2: the blue LED from pin 9.
//
// Wiring:
//   pin 9 -> 220 Ohm resistor -> blue LED long leg; LED short leg -> GND
//
// The lesson's sketch already sets pin 9 HIGH, a 5 V output. The pin drops
// about 0.2 V inside the chip at this current, so this is a little under
// the 8.6 mA from 5V: about 8 mA, well inside the pin's 20 mA rating.
//
// The code is the lesson's own: this exercise is all in the wiring and
// the meter.

// Pin 9 is a 5 V output too, for exercise 2. The Uno track's first lesson
// explains these lines.
const int LED_PIN = 9;

void setup() {
  Serial.begin(9600);
  Serial.println("1.9 V across 220 Ohm is 8.6 mA, under the LED's 20 mA.");
  pinMode(LED_PIN, OUTPUT);
  digitalWrite(LED_PIN, HIGH);
}

void loop() {
  // Nothing to repeat: the 5V pin and the resistor set the current.
}
