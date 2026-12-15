// Lesson 09, exercise 2: a knob on A0, printed as volts and percent.
//
// Wiring:
//   knob outer leg -> GND, other outer leg -> 5V, middle leg -> A0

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
    float volts = raw * 5.0 / 1024.0;
    // 1023 is the knob turned all the way, so it maps to 100.
    long percent = map(raw, 0, 1023, 0, 100);
    Serial.print("volts: ");
    Serial.print(volts, 2);
    Serial.print(" percent: ");
    Serial.println(percent);
  }
}
