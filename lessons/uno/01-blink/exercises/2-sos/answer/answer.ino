// Lesson 01, exercise 2: blink SOS in Morse code.

const int LED_PIN = LED_BUILTIN;
const unsigned long SHORT_MS = 100;
const unsigned long LONG_MS = 300;
const unsigned long GAP_MS = 100;
// Each flash already ends with GAP_MS off, so these are what is added on top.
const unsigned long LETTER_EXTRA_MS = 300 - GAP_MS;
const unsigned long WORD_EXTRA_MS = 700 - GAP_MS;

void setup() {
  pinMode(LED_PIN, OUTPUT);
}

void loop() {
  // S
  digitalWrite(LED_PIN, HIGH);
  delay(SHORT_MS);
  digitalWrite(LED_PIN, LOW);
  delay(GAP_MS);
  digitalWrite(LED_PIN, HIGH);
  delay(SHORT_MS);
  digitalWrite(LED_PIN, LOW);
  delay(GAP_MS);
  digitalWrite(LED_PIN, HIGH);
  delay(SHORT_MS);
  digitalWrite(LED_PIN, LOW);
  delay(GAP_MS + LETTER_EXTRA_MS);
  // O
  digitalWrite(LED_PIN, HIGH);
  delay(LONG_MS);
  digitalWrite(LED_PIN, LOW);
  delay(GAP_MS);
  digitalWrite(LED_PIN, HIGH);
  delay(LONG_MS);
  digitalWrite(LED_PIN, LOW);
  delay(GAP_MS);
  digitalWrite(LED_PIN, HIGH);
  delay(LONG_MS);
  digitalWrite(LED_PIN, LOW);
  delay(GAP_MS + LETTER_EXTRA_MS);
  // S
  digitalWrite(LED_PIN, HIGH);
  delay(SHORT_MS);
  digitalWrite(LED_PIN, LOW);
  delay(GAP_MS);
  digitalWrite(LED_PIN, HIGH);
  delay(SHORT_MS);
  digitalWrite(LED_PIN, LOW);
  delay(GAP_MS);
  digitalWrite(LED_PIN, HIGH);
  delay(SHORT_MS);
  digitalWrite(LED_PIN, LOW);
  delay(GAP_MS + WORD_EXTRA_MS);
}
