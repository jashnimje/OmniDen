// Lesson 12, exercise 2: an active buzzer beeps in bursts of three.
//
// Same wiring as the lesson, with an active buzzer in place of the passive one.

const int BUZZER_PIN = 8;
const int BEEPS = 3;
const unsigned long BEEP_MS = 100;
const unsigned long BURST_MS = 2000;

unsigned long lastBurst = 0;
unsigned int bursts = 0;
bool first = true;

void setup() {
  pinMode(BUZZER_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Active buzzer on pin 8.");
}

void loop() {
  unsigned long now = millis();
  if (first || now - lastBurst >= BURST_MS) {
    first = false;
    lastBurst = now;
    bursts++;
    Serial.print("Burst ");
    Serial.println(bursts);
    // The buzzer makes its own note; HIGH only turns the transistor on.
    // 600 ms of short delays is fine: there is nothing else to do.
    for (int i = 0; i < BEEPS; i++) {
      digitalWrite(BUZZER_PIN, HIGH);
      delay(BEEP_MS);
      digitalWrite(BUZZER_PIN, LOW);
      delay(BEEP_MS);
    }
  }
}
