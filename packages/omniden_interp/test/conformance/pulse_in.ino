// pulseIn times an echo. The test raises pin 4 for 1160 us, 200 us after
// the trigger.
void setup() {
  Serial.begin(115200);
  pinMode(3, OUTPUT);
  pinMode(4, INPUT);
  digitalWrite(3, HIGH);
  delayMicroseconds(10);
  digitalWrite(3, LOW);
  unsigned long us = pulseIn(4, HIGH, 30000);
  Serial.println(us >= 1155 && us <= 1165 ? "echo about 1160" : "wrong echo");
  float cm = us * 0.0343 / 2;
  Serial.println(cm >= 19.8 && cm <= 20.0 ? "about 20 cm" : "wrong distance");
  unsigned long none = pulseIn(4, HIGH, 5000);
  Serial.println(none);
}

void loop() {}
