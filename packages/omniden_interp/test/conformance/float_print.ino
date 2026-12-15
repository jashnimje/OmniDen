// Serial.print of floats with the default and given digits.
void setup() {
  Serial.begin(115200);
  float v = 3.14159;
  Serial.println(v);
  Serial.println(v, 0);
  Serial.println(v, 1);
  Serial.println(v, 4);
  Serial.println(-v, 3);
  Serial.println(1.999, 2);
  Serial.println(0.005, 2);
  Serial.println(2.5, 0);
  Serial.println(-0.0001, 2);
  Serial.println(123456.789, 2);
  Serial.println(5e9);
  Serial.println(-5e9);
  Serial.println(1.0 / 0.0);
  Serial.println(sqrt(-4.0));
  float t = 21.65;
  Serial.print("temp: ");
  Serial.print(t, 1);
  Serial.println(" C");
  Serial.println(100.0);
  Serial.println(0.1 + 0.2, 6);
}

void loop() {}
