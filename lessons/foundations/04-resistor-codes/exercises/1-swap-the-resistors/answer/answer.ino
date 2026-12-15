// Foundations 04, exercise 1: the same two resistors, swapped.
//
// Wiring:
//   5V -> 4.7 kOhm (yellow violet red) -> A0
//   A0 -> 10 kOhm (brown black orange) -> GND
//
// The lower resistor sets the share: 5 x 10 / 14.7 = 3.40 V.

const int SENSE_PIN = A0;
const float SUPPLY_VOLTS = 5.0;

void setup() {
  Serial.begin(9600);
}

void loop() {
  float volts = analogRead(SENSE_PIN) * SUPPLY_VOLTS / 1023.0;
  Serial.print("volts: ");
  Serial.println(volts, 2);
  delay(500);
}
