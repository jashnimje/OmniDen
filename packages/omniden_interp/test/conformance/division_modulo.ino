// Integer division truncates toward zero and % takes the dividend's sign.
void setup() {
  Serial.begin(115200);
  Serial.println(7 / 2);
  Serial.println(-7 / 2);
  Serial.println(7 / -2);
  Serial.println(-7 / -2);
  Serial.println(7 % 3);
  Serial.println(-7 % 3);
  Serial.println(7 % -3);
  Serial.println(-7 % -3);
  unsigned int u = 65000u;
  Serial.println(u / 7);
  Serial.println(u % 7);
  long l = -100000L;
  Serial.println(l / 7);
  Serial.println(l % 7);
  Serial.println(1000 / 3 * 3);
  Serial.println(1000 * 3 / 3);
  float f = 7 / 2;
  Serial.println(f);
  float g = 7 / 2.0;
  Serial.println(g);
}

void loop() {}
