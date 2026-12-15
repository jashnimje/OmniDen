// Lesson 08, exercise 2: a held button keeps the green LED on,
// while the red one keeps blinking.

const int BUTTON_PIN = 2;
const int RED_PIN = 9;
const int GREEN_PIN = 10;
const unsigned long RED_MS = 500;
const unsigned long GREEN_MS = 200;

unsigned long redLast = 0;
unsigned long greenLast = 0;
bool redOn = false;
bool greenOn = false;

void setup() {
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  pinMode(RED_PIN, OUTPUT);
  pinMode(GREEN_PIN, OUTPUT);
}

void loop() {
  unsigned long now = millis();

  if (now - redLast >= RED_MS) {
    redLast = now;
    redOn = !redOn;
    digitalWrite(RED_PIN, redOn ? HIGH : LOW);
  }

  // The green timing runs on while the button is held, so letting go
  // drops straight back into the blink.
  if (now - greenLast >= GREEN_MS) {
    greenLast = now;
    greenOn = !greenOn;
  }

  // Read on every pass: nothing waits, so the button answers within
  // a fraction of a millisecond.
  bool pressed = digitalRead(BUTTON_PIN) == LOW;
  digitalWrite(GREEN_PIN, pressed || greenOn ? HIGH : LOW);
}
