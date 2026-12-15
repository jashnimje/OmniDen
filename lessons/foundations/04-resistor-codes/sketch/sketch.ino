// Foundations 04: resistor colour codes, proved with a divider.
//
// Wiring:
//   5V -> 10 kOhm (brown black orange) -> A0
//   A0 -> 4.7 kOhm (yellow violet red) -> GND
//
// If the bands were read right, A0 sits at 5 x 4.7 / 14.7 = 1.60 V.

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
