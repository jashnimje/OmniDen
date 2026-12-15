// Lesson 18, exercise 1: the built-in LED is on while the count is odd.

const int BUTTON_PIN = 2;
const int LED_PIN = LED_BUILTIN;
const unsigned long BUSY_MS = 500;

volatile unsigned int presses = 0;
unsigned int shown = 0;

void onPress() {
  presses++;
}

void setup() {
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Press the button.");
  attachInterrupt(digitalPinToInterrupt(BUTTON_PIN), onPress, FALLING);
}

void loop() {
  noInterrupts();
  unsigned int count = presses;
  interrupts();

  if (count != shown) {
    Serial.print("presses: ");
    Serial.println(count);
    shown = count;
  }
  // The lowest bit of a number is 1 exactly when the number is odd.
  digitalWrite(LED_PIN, count % 2 == 1 ? HIGH : LOW);

  delay(BUSY_MS);
}
