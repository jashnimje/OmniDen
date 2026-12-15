// Foundations 04, exercise 2: two 5-band resistors.
//
// Wiring:
//   5V -> 10 kOhm (brown black black red brown) -> A0
//   A0 -> 10 kOhm (brown black black red brown) -> GND
//
// Equal resistors split the supply in half: 5 x 10 / 20 = 2.50 V.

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
