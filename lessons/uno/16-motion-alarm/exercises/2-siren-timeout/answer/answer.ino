// Lesson 16, exercise 2: the siren stops on its own after 20 s and the
// alarm goes back to watching.
//
// Wiring:
//   PIR VCC -> 5V, PIR OUT -> pin 2, PIR GND -> GND
//   pin 3 -> button -> GND
//   pin 8 -> passive buzzer + ; buzzer - -> GND
//   LCD GND -> GND, VCC -> 5V, SDA -> A4, SCL -> A5

#include <Wire.h>
#include <LiquidCrystal_I2C.h>

const int PIR_PIN = 2;
const int BUTTON_PIN = 3;
const int BUZZER_PIN = 8;

const unsigned long DEBOUNCE_MS = 50;
const unsigned long SIREN_STEP_MS = 300;
const unsigned int SIREN_HIGH_HZ = 880;
const unsigned int SIREN_LOW_HZ = 660;
const unsigned long SIREN_LIMIT_MS = 20000;

// The alarm is always in exactly one of these, and each one decides for
// itself what a press or a movement means.
enum State { IDLE, ARMED, TRIGGERED };
State state = IDLE;

LiquidCrystal_I2C lcd(0x27, 16, 2);

int stableButton = HIGH;
int lastButton = HIGH;
unsigned long buttonChangedMs = 0;

unsigned long triggeredMs = 0;

bool sirenHigh = false;
unsigned long sirenStepMs = 0;

// True once per press: the reading has to stay the same for DEBOUNCE_MS
// before it counts, so the contacts' bounce is ignored.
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

void show(const char *top, const char *bottom) {
  lcd.clear();
  lcd.print(top);
  lcd.setCursor(0, 1);
  lcd.print(bottom);
}

// Every change of state goes through here, so the screen, the buzzer and
// the serial line always agree with the state.
void enter(State next) {
  state = next;
  switch (next) {
    case IDLE:
      noTone(BUZZER_PIN);
      show("Alarm off", "Press to arm");
      Serial.println("State: idle");
      break;
    case ARMED:
      // Arriving here from TRIGGERED stops the siren too.
      noTone(BUZZER_PIN);
      show("Armed", "Press to disarm");
      Serial.println("State: armed");
      break;
    case TRIGGERED:
      show("MOTION!", "Press to stop");
      Serial.println("State: triggered");
      triggeredMs = millis();
      sirenHigh = true;
      sirenStepMs = millis();
      tone(BUZZER_PIN, SIREN_HIGH_HZ);
      break;
  }
}

// Swaps between two notes, and calls tone() only when the note changes.
void soundSiren() {
  if (millis() - sirenStepMs < SIREN_STEP_MS) {
    return;
  }
  sirenStepMs = millis();
  sirenHigh = !sirenHigh;
  tone(BUZZER_PIN, sirenHigh ? SIREN_HIGH_HZ : SIREN_LOW_HZ);
}

void setup() {
  // The PIR drives its own output high and low, so no pull-up.
  pinMode(PIR_PIN, INPUT);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  Serial.begin(9600);
  lcd.init();
  lcd.backlight();
  enter(IDLE);
}

void loop() {
  bool pressed = buttonPressed();
  switch (state) {
    case IDLE:
      if (pressed) {
        enter(ARMED);
      }
      break;
    case ARMED:
      if (pressed) {
        enter(IDLE);
      } else if (digitalRead(PIR_PIN) == HIGH) {
        enter(TRIGGERED);
      }
      break;
    case TRIGGERED:
      if (pressed) {
        enter(IDLE);
      } else if (millis() - triggeredMs >= SIREN_LIMIT_MS) {
        enter(ARMED);
      } else {
        soundSiren();
      }
      break;
  }
}
