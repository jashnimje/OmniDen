// Foundations 01, exercise 1: a button opens and closes the loop.
//
// Wiring:
//   5V -> 330 Ohm -> LED long leg; LED short leg -> button -> GND

void setup() {
  Serial.begin(9600);
  Serial.println("Hold the button to close the loop.");
}

void loop() {
  // The button is in the loop itself, so no code reads it.
}
