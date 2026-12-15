// Foundations 08, exercise 2: a dry hand modelled as a 10 kOhm resistor.
//
// Wiring:
//   5V -> 10 kOhm resistor -> GND
//
// 5 V / 10000 Ohm = 0.5 mA, a tingle. 12 V / 10000 Ohm = 1.2 mA, barely
// felt. At mains the skin breaks down and the path is back to 1 to 2 kOhm.

void setup() {
  Serial.begin(9600);
  Serial.println("5 V: 0.5 mA. 12 V: 1.2 mA. Dry skin holds at low voltage.");
}

void loop() {
}
