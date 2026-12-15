// Lesson 16, exercise 1: an exit delay, so you can arm the alarm and walk
// away before it starts watching.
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
const unsigned long EXIT_DELAY_MS = 10000;
const unsigned long SIREN_STEP_MS = 300;
const unsigned int SIREN_HIGH_HZ = 880;
const unsigned int SIREN_LOW_HZ = 660;

// The alarm is always in exactly one of these, and each one decides for
// itself what a press or a movement means.
enum State { IDLE, ARMING, ARMED, TRIGGERED };
State state = IDLE;

LiquidCrystal_I2C lcd(0x27, 16, 2);

int stableButton = HIGH;
int lastButton = HIGH;
unsigned long buttonChangedMs = 0;

unsigned long armingStartMs = 0;
unsigned long secondsShown = 0;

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
    case ARMING:
      show("Arming...", "");
      Serial.println("State: arming");
      armingStartMs = millis();
      secondsShown = 0;
      break;
    case ARMED:
      show("Armed", "Press to disarm");
      Serial.println("State: armed");
      break;
    case TRIGGERED:
      show("MOTION!", "Press to stop");
      Serial.println("State: triggered");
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

// Counts the seconds left on the bottom line, rewriting it only when the
// number changes, so the screen does not flicker.
void showSecondsLeft() {
  unsigned long elapsed = millis() - armingStartMs;
  unsigned long left = (EXIT_DELAY_MS - elapsed + 999) / 1000;
  if (left == secondsShown) {
    return;
  }
  secondsShown = left;
  lcd.setCursor(0, 1);
  lcd.print("Leave: ");
  lcd.print(left);
  lcd.print(" s  ");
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
        enter(ARMING);
      }
      break;
    case ARMING:
      // The PIR is not read here at all: you are still in the room.
      if (pressed) {
        enter(IDLE);
      } else if (millis() - armingStartMs >= EXIT_DELAY_MS) {
        enter(ARMED);
      } else {
        showSecondsLeft();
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
      } else {
        soundSiren();
      }
      break;
  }
}
