// Lesson 08: two LEDs blink at two rates, with no delay().
//
// Wiring:
//   pin 9  -> 220 Ohm resistor -> red LED long leg; short leg -> GND
//   pin 10 -> 220 Ohm resistor -> green LED long leg; short leg -> GND

const int RED_PIN = 9;
const int GREEN_PIN = 10;
const unsigned long RED_MS = 500;
const unsigned long GREEN_MS = 200;

// unsigned long, the type millis() returns, so the subtraction below
// wraps the same way the counter does.
unsigned long redLast = 0;
unsigned long greenLast = 0;
bool redOn = false;
bool greenOn = false;

void setup() {
  pinMode(RED_PIN, OUTPUT);
  pinMode(GREEN_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Two LEDs, two rates.");
}

void loop() {
  // One reading of the clock, so both tasks judge the same moment.
  unsigned long now = millis();

  // Subtract, then compare: this stays right when millis() rolls over.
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
}
