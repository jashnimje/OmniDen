// ESP32 lesson 12, exercise 1: count the starts.
//
// Wiring:
//   IO33 -> button -> GND
//   IO23 -> 220 Ohm resistor -> yellow LED long leg; LED short leg -> GND
//
// Each press steps the lamp's brightness, 0 to 4. The level is kept in
// flash with Preferences, so the lamp comes back at the same brightness
// after a reset or a power cut.

#include <Preferences.h>

const int BUTTON_PIN = 33;
const int LED_PIN = 23;
const int PWM_HZ = 5000;
const int PWM_BITS = 8;
const int MAX_LEVEL = 4;
const int FIRST_LEVEL = 2;
const unsigned long DEBOUNCE_MS = 50;

// A namespace groups the keys of one sketch, so two sketches never
// overwrite each other's settings.
const char *NAMESPACE = "lamp";
const char *LEVEL_KEY = "level";
const char *STARTS_KEY = "starts";

Preferences prefs;
int level = FIRST_LEVEL;

int stableButton = HIGH;
int lastButton = HIGH;
unsigned long buttonChangedMs = 0;

// True once per press, after the reading has held still for DEBOUNCE_MS.
bool buttonPressed() {
  int reading = digitalRead(BUTTON_PIN);
  if (reading != lastButton) {
    lastButton = reading;
    buttonChangedMs = millis();
  }
  if (millis() - buttonChangedMs >= DEBOUNCE_MS && reading != stableButton) {
    stableButton = reading;
    return stableButton == LOW;
  }
  return false;
}

void showLevel() {
  ledcWrite(LED_PIN, level * 255 / MAX_LEVEL);
}

void setup() {
  Serial.begin(115200);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  ledcAttach(LED_PIN, PWM_HZ, PWM_BITS);

  // false: open it to read and write.
  prefs.begin(NAMESPACE, false);
  // The second value is what to use when the key was never written.
  level = prefs.getInt(LEVEL_KEY, FIRST_LEVEL);
  Serial.printf("Saved level: %d\n", level);
  // Read, add one, write back: one write per start.
  unsigned int starts = prefs.getUInt(STARTS_KEY, 0) + 1;
  prefs.putUInt(STARTS_KEY, starts);
  Serial.printf("Start number %u\n", starts);
  showLevel();
}

void loop() {
  if (!buttonPressed()) {
    return;
  }
  level = level == MAX_LEVEL ? 0 : level + 1;
  showLevel();
  // Written only when it changes: flash wears out with writing.
  prefs.putInt(LEVEL_KEY, level);
  Serial.printf("Level %d of %d, saved\n", level, MAX_LEVEL);
}
