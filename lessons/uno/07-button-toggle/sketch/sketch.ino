// Lesson 07: each press of the button toggles the LED, with debouncing.
//
// Wiring:
//   pin 2 -> button -> GND
//   pin 9 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int BUTTON_PIN = 2;
const int LED_PIN = 9;
// Longer than the contacts chatter for (a few ms), short enough to feel instant.
const unsigned long DEBOUNCE_MS = 30;

// Both live outside loop() so they are remembered between passes.
bool ledOn = false;
bool wasPressed = false;

void setup() {
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Press the button to toggle the LED.");
}

void loop() {
  bool pressed = digitalRead(BUTTON_PIN) == LOW;
  if (pressed == wasPressed) {
    return;
  }

  // The reading changed, but the first change can be a bounce. Wait for the
  // contacts to settle, then read again and trust only that.
  delay(DEBOUNCE_MS);
  pressed = digitalRead(BUTTON_PIN) == LOW;
  if (pressed == wasPressed) {
    return;
  }
  wasPressed = pressed;

  // Only the edge from up to down toggles; letting go changes nothing.
  if (pressed) {
    ledOn = !ledOn;
    digitalWrite(LED_PIN, ledOn ? HIGH : LOW);
    Serial.println(ledOn ? "LED on" : "LED off");
  }
}
