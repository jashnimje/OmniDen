// Lesson 07, exercise 1: toggle the LED and count the presses.
//
// Wiring:
//   pin 2 -> button -> GND
//   pin 9 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int BUTTON_PIN = 2;
const int LED_PIN = 9;
const unsigned long DEBOUNCE_MS = 30;

bool ledOn = false;
bool wasPressed = false;
unsigned long presses = 0;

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
  delay(DEBOUNCE_MS);
  pressed = digitalRead(BUTTON_PIN) == LOW;
  if (pressed == wasPressed) {
    return;
  }
  wasPressed = pressed;

  if (pressed) {
    ledOn = !ledOn;
    digitalWrite(LED_PIN, ledOn ? HIGH : LOW);
    // Counted after the debounce, so a bouncing press still counts once.
    presses++;
    Serial.print("Presses: ");
    Serial.println(presses);
  }
}
