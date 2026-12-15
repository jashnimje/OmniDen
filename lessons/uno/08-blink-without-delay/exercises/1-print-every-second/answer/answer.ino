// Lesson 08, exercise 1: a third task prints the seconds.

const int RED_PIN = 9;
const int GREEN_PIN = 10;
const unsigned long RED_MS = 500;
const unsigned long GREEN_MS = 200;
const unsigned long PRINT_MS = 1000;

unsigned long redLast = 0;
unsigned long greenLast = 0;
unsigned long printLast = 0;
bool redOn = false;
bool greenOn = false;
unsigned long seconds = 0;

void setup() {
  pinMode(RED_PIN, OUTPUT);
  pinMode(GREEN_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Two LEDs, two rates.");
}

void loop() {
  unsigned long now = millis();

  if (now - redLast >= RED_MS) {
    redLast = now;
    redOn = !redOn;
    digitalWrite(RED_PIN, redOn ? HIGH : LOW);
  }

  if (now - greenLast >= GREEN_MS) {
    greenLast = now;
    greenOn = !greenOn;
    digitalWrite(GREEN_PIN, greenOn ? HIGH : LOW);
  }

  // Serial.print drops the text in a 64-byte buffer and returns at once,
  // so a short line does not hold up the LEDs.
  if (now - printLast >= PRINT_MS) {
    printLast = now;
    seconds++;
    Serial.print("seconds: ");
    Serial.println(seconds);
  }
}
