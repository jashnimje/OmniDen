// Lesson 01, exercise 1: blink five times a second.

const int LED_PIN = LED_BUILTIN;
// One blink takes 1000 ms / 5 = 200 ms, split evenly between on and off.
const unsigned long ON_MS = 100;
const unsigned long OFF_MS = 100;

unsigned long blinks = 0;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Hello from the Uno.");
}

void loop() {
  digitalWrite(LED_PIN, HIGH);
  delay(ON_MS);
  digitalWrite(LED_PIN, LOW);
  delay(OFF_MS);

  blinks++;
  Serial.print("Blink ");
  Serial.println(blinks);
}
