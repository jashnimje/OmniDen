// Lesson 12, exercise 1: a 3 second siren when "alarm" is typed.

const int BUZZER_PIN = 8;
const unsigned int LOW_HZ = 1500;
const unsigned int HIGH_HZ = 2500;
const unsigned long SWITCH_MS = 250;
const unsigned long ALARM_MS = 3000;

bool sounding = false;
bool highNote = false;
unsigned long startedAt = 0;
unsigned long lastSwitch = 0;

void setup() {
  pinMode(BUZZER_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Type alarm to sound it.");
}

void loop() {
  unsigned long now = millis();

  if (Serial.available() > 0) {
    String line = Serial.readStringUntil('\n');
    // The serial monitor may send \r before \n; trim drops both.
    line.trim();
    if (line == "alarm" && !sounding) {
      Serial.println("Alarm");
      sounding = true;
      startedAt = now;
      lastSwitch = now;
      highNote = false;
      tone(BUZZER_PIN, LOW_HZ);
    }
  }

  if (!sounding) return;

  if (now - startedAt >= ALARM_MS) {
    noTone(BUZZER_PIN);
    sounding = false;
    Serial.println("Quiet");
  } else if (now - lastSwitch >= SWITCH_MS) {
    lastSwitch = now;
    highNote = !highNote;
    tone(BUZZER_PIN, highNote ? HIGH_HZ : LOW_HZ);
  }
}
