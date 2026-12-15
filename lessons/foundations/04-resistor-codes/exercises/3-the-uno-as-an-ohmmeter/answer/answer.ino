// Foundations 04, exercise 3: the Uno works out the lower resistor.
//
// Wiring:
//   5V -> 10 kOhm (brown black orange) -> A0
//   A0 -> the resistor to measure, 4.7 kOhm here -> GND

const int SENSE_PIN = A0;
const float SUPPLY_VOLTS = 5.0;
const float KNOWN_OHMS = 10000.0;

void setup() {
  Serial.begin(9600);
}

void loop() {
  float volts = analogRead(SENSE_PIN) * SUPPLY_VOLTS / 1023.0;
  // One current flows through both resistors, so their resistances are in
  // the same ratio as their voltages.
  float ohms = KNOWN_OHMS * volts / (SUPPLY_VOLTS - volts);
  Serial.print("ohms: ");
  Serial.println(ohms, 0);
  delay(500);
}
