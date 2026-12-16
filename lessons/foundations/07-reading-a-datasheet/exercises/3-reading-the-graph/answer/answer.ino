// Foundations 07, exercise 3: the forward voltage graph at a lower current.
//
// Wiring:
//   5V -> 470 Ohm resistor -> blue LED long leg; LED short leg -> GND
//
// The graph gives about 2.9 V near 4 mA. (5 - 2.9) / 470 = 4.5 mA, a
// quarter of the 20 mA the datasheet measures brightness at.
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
