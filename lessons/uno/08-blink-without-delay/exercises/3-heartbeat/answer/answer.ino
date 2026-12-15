// Lesson 08, exercise 3: the red LED flashes 100 ms on, 900 ms off.

const int RED_PIN = 9;
const int GREEN_PIN = 10;
const unsigned long RED_ON_MS = 100;
const unsigned long RED_OFF_MS = 900;
const unsigned long GREEN_MS = 200;

unsigned long redLast = 0;
unsigned long greenLast = 0;
bool redOn = false;
bool greenOn = false;

void setup() {
  pinMode(RED_PIN, OUTPUT);
  pinMode(GREEN_PIN, OUTPUT);
}

void loop() {
  unsigned long now = millis();

  // How long to wait depends on which half of the beat we are in.
  unsigned long redWait = redOn ? RED_ON_MS : RED_OFF_MS;
  if (now - redLast >= redWait) {
    redLast = now;
    redOn = !redOn;
    digitalWrite(RED_PIN, redOn ? HIGH : LOW);
  }

  if (now - greenLast >= GREEN_MS) {
    greenLast = now;
    greenOn = !greenOn;
    digitalWrite(GREEN_PIN, greenOn ? HIGH : LOW);
  }
}
