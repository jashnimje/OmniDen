// Lesson 07, exercise 3: debounce with millis() instead of delay().
//
// Wiring:
//   pin 2 -> button -> GND
//   pin 9 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int BUTTON_PIN = 2;
const int LED_PIN = 9;
const unsigned long DEBOUNCE_MS = 30;

bool ledOn = false;
bool wasPressed = false;
bool lastReading = false;
unsigned long readingChangedAt = 0;

void setup() {
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Press the button to toggle the LED.");
}

void loop() {
  bool reading = digitalRead(BUTTON_PIN) == LOW;
  // Every bounce restarts the wait, so only a reading that holds counts.
  if (reading != lastReading) {
    lastReading = reading;
    readingChangedAt = millis();
  }
  if (millis() - readingChangedAt < DEBOUNCE_MS || reading == wasPressed) {
    return;
  }
  wasPressed = reading;

  if (wasPressed) {
    ledOn = !ledOn;
    digitalWrite(LED_PIN, ledOn ? HIGH : LOW);
    Serial.println(ledOn ? "LED on" : "LED off");
  }
}
