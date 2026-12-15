// Foundations 02, exercise 2: two loops share the rails.
//
// Wiring:
//   5V rail -> 330 Ohm, e10 to i10 -> LED h10 to h11 -> GND rail
//   5V rail -> 330 Ohm, e20 to i20 -> LED h20 to h21 -> GND rail

void setup() {
  Serial.begin(9600);
  Serial.println("Each LED has its own loop, and both loops share the rails.");
}

void loop() {
}
