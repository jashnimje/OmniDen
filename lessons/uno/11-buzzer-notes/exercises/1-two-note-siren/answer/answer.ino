// Lesson 11, exercise 1: a two-note siren that never blocks.

const int BUZZER_PIN = 8;
const unsigned int LOW_HZ = 600;
const unsigned int HIGH_HZ = 900;
const unsigned long SWITCH_MS = 300;

unsigned long lastSwitch = 0;
bool highNote = false;

void setup() {
  pinMode(BUZZER_PIN, OUTPUT);
  // No duration: the note plays until the next tone() replaces it.
  tone(BUZZER_PIN, LOW_HZ);
}

void loop() {
  unsigned long now = millis();
  if (now - lastSwitch >= SWITCH_MS) {
    lastSwitch = now;
    highNote = !highNote;
    tone(BUZZER_PIN, highNote ? HIGH_HZ : LOW_HZ);
  }
}
