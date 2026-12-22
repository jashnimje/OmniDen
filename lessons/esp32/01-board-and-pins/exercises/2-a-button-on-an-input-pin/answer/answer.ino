// ESP32 lesson 01, exercise 2: a button on an input-only pin.
//
// Wiring:
//   IO34 -> button -> GND, and IO34 -> 10 kOhm -> 3V3
//   IO23 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// GPIO 34 to 39 have no pull-up inside, so the 10 kOhm on the board holds
// the pin at 3.3 V while the button is open.

const int BUTTON_PIN = 34;
const int LED_PIN = 23;

void setup() {
  Serial.begin(115200);
  pinMode(BUTTON_PIN, INPUT);
  pinMode(LED_PIN, OUTPUT);
}

void loop() {
  bool pressed = digitalRead(BUTTON_PIN) == LOW;
  digitalWrite(LED_PIN, pressed ? HIGH : LOW);
}
