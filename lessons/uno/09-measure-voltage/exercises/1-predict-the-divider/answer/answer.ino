// Lesson 09, exercise 1: the same sketch reads the new divider.
//
// Wiring:
//   5V -> 10 kOhm -> middle -> 4.7 kOhm -> GND
//   middle -> A0

const int SENSE_PIN = A0;
const unsigned long PRINT_MS = 500;

unsigned long lastPrint = 0;

void setup() {
  Serial.begin(9600);
}

void loop() {
  unsigned long now = millis();
  if (now - lastPrint >= PRINT_MS) {
    lastPrint = now;
    int raw = analogRead(SENSE_PIN);
    // 1024 steps share the 5 V reference. The .0 keeps the fraction.
    float volts = raw * 5.0 / 1024.0;
    // "name: value" is what the plotter reads.
    Serial.print("volts: ");
    Serial.println(volts, 2);
  }
}
