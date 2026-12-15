// map, constrain, min, max and abs.
void setup() {
  Serial.begin(115200);
  Serial.println(map(512, 0, 1023, 0, 255));
  Serial.println(map(1023, 0, 1023, 0, 255));
  Serial.println(map(0, 0, 1023, 255, 0));
  Serial.println(map(50, 0, 100, -10, 10));
  Serial.println(map(-5, 0, 10, 0, 100));
  Serial.println(map(5, 0, 10, 0, 7));
  Serial.println(map(30000, 0, 32767, 0, 1000));
  Serial.println(constrain(-4, 0, 10));
  Serial.println(constrain(4, 0, 10));
  Serial.println(constrain(14, 0, 10));
  Serial.println(constrain(2.5, 0.0, 1.0));
  Serial.println(max(7, 12));
  Serial.println(min(-1, 3));
  Serial.println(abs(-123));
  Serial.println(abs(4.5));
  int v = analogRead(A0);
  Serial.println(map(v, 0, 1023, 0, 100));
}

void loop() {}
