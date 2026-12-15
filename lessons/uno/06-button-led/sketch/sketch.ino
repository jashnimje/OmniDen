// Lesson 06: a button turns the LED on.
//
// Wiring:
//   pin 2 -> button -> GND
//   pin 9 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int BUTTON_PIN = 2;
const int LED_PIN = 9;

void setup() {
  // The pin's own pull-up holds it at 5 V while the button is open.
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Press the button.");
}

void loop() {
  // Pressed joins the pin to GND, so pressed reads LOW: active low.
  bool pressed = digitalRead(BUTTON_PIN) == LOW;
  digitalWrite(LED_PIN, pressed ? HIGH : LOW);
}
