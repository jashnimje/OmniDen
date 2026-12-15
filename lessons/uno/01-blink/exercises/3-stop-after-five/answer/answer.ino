// Lesson 01, exercise 3: blink five times, then stay off.

const int LED_PIN = LED_BUILTIN;
const unsigned long ON_MS = 500;
const unsigned long OFF_MS = 500;
const unsigned long MAX_BLINKS = 5;

unsigned long blinks = 0;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Hello from the Uno.");
}

void loop() {
  // loop() keeps running after the fifth blink; it just has nothing left to do.
  if (blinks >= MAX_BLINKS) {
    return;
  }
  digitalWrite(LED_PIN, HIGH);
  delay(ON_MS);
  digitalWrite(LED_PIN, LOW);
  delay(OFF_MS);

  blinks++;
  Serial.print("Blink ");
  Serial.println(blinks);
  if (blinks == MAX_BLINKS) {
    Serial.println("Done.");
  }
}
