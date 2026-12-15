// Lesson 10, exercise 3: time how long each pulse from the sensor lasts.

const int PIR_PIN = 2;
const int LED_PIN = 9;
const unsigned long WARM_UP_MS = 60000;

bool wasMotion = false;
unsigned long roseAt = 0;

void setup() {
  pinMode(PIR_PIN, INPUT);
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Warming up. Keep still for 60 s.");
  delay(WARM_UP_MS);
  Serial.println("Ready");
}

void loop() {
  bool motion = digitalRead(PIR_PIN) == HIGH;
  digitalWrite(LED_PIN, motion ? HIGH : LOW);
  if (motion && !wasMotion) {
    roseAt = millis();
  }
  if (!motion && wasMotion) {
    // 1000.0 makes this a float division, so the tenths survive.
    float seconds = (millis() - roseAt) / 1000.0;
    Serial.print("High for ");
    Serial.print(seconds, 1);
    Serial.println(" s");
  }
  wasMotion = motion;
}
