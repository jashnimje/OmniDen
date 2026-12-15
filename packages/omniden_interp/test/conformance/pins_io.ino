// Digital and analog pins. The test holds pin 4 low, pulls pin 5 up and
// sets A0 to 612.
void setup() {
  Serial.begin(115200);
  pinMode(4, INPUT);
  pinMode(5, INPUT_PULLUP);
  pinMode(13, OUTPUT);
  Serial.println(digitalRead(4));
  Serial.println(digitalRead(5));
  digitalWrite(13, HIGH);
  Serial.println(digitalRead(13));
  digitalWrite(13, LOW);
  Serial.println(digitalRead(13));
  int raw = analogRead(A0);
  Serial.println(raw);
  float volts = raw * (5.0 / 1023.0);
  Serial.println(volts, 3);
  analogWrite(9, 128);
  tone(8, 440, 100);
  noTone(8);
  Serial.println(HIGH + LOW);
  for (int i = 0; i < 3; i++) {
    digitalWrite(13, !digitalRead(13));
  }
  Serial.println(digitalRead(13));
}

void loop() {}
