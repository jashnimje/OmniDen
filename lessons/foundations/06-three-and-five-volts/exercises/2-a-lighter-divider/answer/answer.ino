// Foundations 06, exercise 2: a level shifter that draws less current.
//
// Wiring:
//   pin 7 -> 4.7 kOhm -> A0
//   A0 -> 10 kOhm -> GND
//
// Pin 7 stands in for a 5 V signal, such as the Uno's TX. A0 stands in for
// the input pin of a 3.3 V board, and reads what that pin would get.

const int SIGNAL_PIN = 7;
const int SENSE_PIN = A0;
const float SUPPLY_VOLTS = 5.0;

void setup() {
  pinMode(SIGNAL_PIN, OUTPUT);
  digitalWrite(SIGNAL_PIN, HIGH);
  Serial.begin(9600);
}

void loop() {
  // 5 x 10 / 14.7 = 3.40 V: still under the 3.6 V a 3.3 V pin takes.
  float volts = analogRead(SENSE_PIN) * SUPPLY_VOLTS / 1023.0;
  Serial.print("volts: ");
  Serial.println(volts, 2);
  delay(500);
}
