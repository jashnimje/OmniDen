// Foundations 01, exercise 3: one loop, one current.
//
// Wiring:
//   5V -> 330 Ohm resistor -> LED long leg; LED short leg -> GND

void setup() {
  Serial.begin(9600);
  Serial.println("One path, so the resistor and the LED carry the same current.");
}

void loop() {
}
