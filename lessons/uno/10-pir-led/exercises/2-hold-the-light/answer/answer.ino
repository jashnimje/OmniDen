// Lesson 10, exercise 2: the sketch holds the LED on for 10 s after
// the last motion, whatever the time pot is set to.

const int PIR_PIN = 2;
const int LED_PIN = 9;
const unsigned long WARM_UP_MS = 60000;
const unsigned long HOLD_MS = 10000;

unsigned long lastMotion = 0;
bool lightOn = false;

void setup() {
  pinMode(PIR_PIN, INPUT);
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Warming up. Keep still for 60 s.");
  delay(WARM_UP_MS);
  Serial.println("Ready");
}

void loop() {
  unsigned long now = millis();
  // Every pass with motion pushes the deadline on, as the H jumper does.
  if (digitalRead(PIR_PIN) == HIGH) {
    lastMotion = now;
    if (!lightOn) {
      lightOn = true;
      digitalWrite(LED_PIN, HIGH);
      Serial.println("Light on");
    }
  }
  if (lightOn && now - lastMotion >= HOLD_MS) {
    lightOn = false;
    digitalWrite(LED_PIN, LOW);
    Serial.println("Light off");
  }
}
