// Lesson 11, exercise 2: a tune kept in arrays, played by one loop.

const int BUZZER_PIN = 8;
const unsigned long BEAT_MS = 250;
const unsigned long REST_MS = 1000;

const unsigned int NOTE_C4 = 262;
const unsigned int NOTE_G4 = 392;
const unsigned int NOTE_A4 = 440;

const unsigned int notes[] = {NOTE_C4, NOTE_C4, NOTE_G4, NOTE_G4,
                              NOTE_A4, NOTE_A4, NOTE_G4};
const unsigned int beats[] = {1, 1, 1, 1, 1, 1, 2};
// Counted from the array, so adding a note needs no other change.
const int NOTE_COUNT = sizeof(notes) / sizeof(notes[0]);

void setup() {
  pinMode(BUZZER_PIN, OUTPUT);
}

void loop() {
  for (int i = 0; i < NOTE_COUNT; i++) {
    unsigned long length = beats[i] * BEAT_MS;
    // 90 % of the beat, so two equal notes in a row sound as two.
    tone(BUZZER_PIN, notes[i], length * 9 / 10);
    delay(length);
  }
  delay(REST_MS);
}
