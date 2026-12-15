// An HC-SR04 with trig on pin 9 and echo on pin 10.
const int trigPin = 9;
const int echoPin = 10;

void setup() {
  Serial.begin(115200);
  pinMode(trigPin, OUTPUT);
  pinMode(echoPin, INPUT);
}

void loop() {
  digitalWrite(trigPin, LOW);
  delayMicroseconds(2);
  digitalWrite(trigPin, HIGH);
  delayMicroseconds(10);
  digitalWrite(trigPin, LOW);
  unsigned long us = pulseIn(echoPin, HIGH, 40000UL);
  float cm = us * 0.0343 / 2;
  Serial.print("cm=");
  Serial.println(cm, 1);
  delay(100);
}
