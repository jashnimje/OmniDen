// Foundations 06, exercise 1: a LOW signal through the divider.
//
// Wiring:
//   GND -> 1 kOhm -> A0 (the wire moved from pin 7, for 0 V in)
//   A0 -> 1 kOhm -> 1 kOhm -> GND (2 kOhm in all)
//
// The code is the lesson's own. Pin 7 still drives HIGH, but nothing is on
// it now: GND at the top stands in for a LOW signal. A0 reads what the
// 3.3 V board's pin would get.

const int SIGNAL_PIN = 7;
const int SENSE_PIN = A0;
const float SUPPLY_VOLTS = 5.0;

void setup() {
  pinMode(SIGNAL_PIN, OUTPUT);
  digitalWrite(SIGNAL_PIN, HIGH);
  Serial.begin(9600);
}

void loop() {
  // 0 V in gives 0 V out: a divider scales, so LOW stays LOW.
  float volts = analogRead(SENSE_PIN) * SUPPLY_VOLTS / 1023.0;
  Serial.print("volts: ");
  Serial.println(volts, 2);
  delay(500);
}
