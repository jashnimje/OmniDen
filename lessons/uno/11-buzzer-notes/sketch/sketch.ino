// Lesson 11: a passive buzzer plays four notes.
//
// Wiring:
//   pin 8 -> buzzer + ; buzzer - -> GND

const int BUZZER_PIN = 8;

const unsigned int NOTE_A4 = 440;
const unsigned int NOTE_CS5 = 554;
const unsigned int NOTE_E5 = 659;
const unsigned int NOTE_A5 = 880;

const unsigned long NOTE_MS = 300;
// Longer than the note, so a gap of quiet keeps the notes apart.
const unsigned long STEP_MS = 400;
const unsigned long REST_MS = 1000;

void setup() {
  pinMode(BUZZER_PIN, OUTPUT);
}

void loop() {
  // tone() hands the note to Timer2 and returns at once, so the
  // delay() is what holds the tune to its beat.
  tone(BUZZER_PIN, NOTE_A4, NOTE_MS);
  delay(STEP_MS);
  tone(BUZZER_PIN, NOTE_CS5, NOTE_MS);
  delay(STEP_MS);
  tone(BUZZER_PIN, NOTE_E5, NOTE_MS);
  delay(STEP_MS);
  tone(BUZZER_PIN, NOTE_A5, NOTE_MS);
  delay(STEP_MS);
  delay(REST_MS);
}
