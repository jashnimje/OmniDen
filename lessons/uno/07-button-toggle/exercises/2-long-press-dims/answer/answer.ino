// Lesson 07, exercise 2: a short press toggles, a long press dims.
//
// Wiring:
//   pin 2 -> button -> GND
//   pin 9 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int BUTTON_PIN = 2;
const int LED_PIN = 9;
const unsigned long DEBOUNCE_MS = 30;
const unsigned long LONG_PRESS_MS = 1000;
const int DIM_LEVEL = 64;  // about 25 % of the time on

bool ledOn = false;
bool wasPressed = false;
unsigned long pressedAt = 0;

void setup() {
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Short press toggles, long press dims.");
}

void loop() {
  bool pressed = digitalRead(BUTTON_PIN) == LOW;
  if (pressed == wasPressed) {
    return;
  }
  delay(DEBOUNCE_MS);
  pressed = digitalRead(BUTTON_PIN) == LOW;
  if (pressed == wasPressed) {
    return;
  }
  wasPressed = pressed;

  if (pressed) {
    pressedAt = millis();
    return;
  }

  // How long it was held is only known once it is let go.
  if (millis() - pressedAt >= LONG_PRESS_MS) {
    ledOn = true;
    analogWrite(LED_PIN, DIM_LEVEL);
    Serial.println("LED dim");
  } else {
    ledOn = !ledOn;
    digitalWrite(LED_PIN, ledOn ? HIGH : LOW);
    Serial.println(ledOn ? "LED on" : "LED off");
  }
}
