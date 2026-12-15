// Lesson 06, exercise 3: the LED lights only while both buttons are held.

const int BUTTON_PIN = 2;
const int BUTTON2_PIN = 3;
const int LED_PIN = 9;

void setup() {
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  pinMode(BUTTON2_PIN, INPUT_PULLUP);
  pinMode(LED_PIN, OUTPUT);
}

void loop() {
  bool first = digitalRead(BUTTON_PIN) == LOW;
  bool second = digitalRead(BUTTON2_PIN) == LOW;
  digitalWrite(LED_PIN, first && second ? HIGH : LOW);
}
