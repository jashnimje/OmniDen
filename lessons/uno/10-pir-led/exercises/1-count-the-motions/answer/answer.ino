// Lesson 10, exercise 1: count each new motion.

const int PIR_PIN = 2;
const int LED_PIN = 9;
const unsigned long WARM_UP_MS = 60000;

bool wasMotion = false;
unsigned int visits = 0;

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
  // Only the rising edge is a new visit; staying high is the same one.
  if (motion && !wasMotion) {
    visits++;
    Serial.print("Motion ");
    Serial.println(visits);
  }
  wasMotion = motion;
}
