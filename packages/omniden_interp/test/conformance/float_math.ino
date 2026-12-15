// Float arithmetic; on AVR double is the same 32-bit float.
void setup() {
  Serial.begin(115200);
  float a = 0.1;
  float sum = 0;
  for (int i = 0; i < 10; i++) sum += a;
  Serial.println(sum, 7);
  Serial.println(sum == 1.0 ? "equal" : "not equal");
  double d = 0.1;
  double dsum = 0;
  for (int i = 0; i < 10; i++) dsum += d;
  Serial.println(dsum == 1.0 ? "equal" : "not equal");
  Serial.println(sqrt(2.0), 6);
  Serial.println(pow(2, 10));
  Serial.println(sin(PI / 6), 4);
  Serial.println(cos(0));
  Serial.println(atan2(1, 1) * 4, 5);
  Serial.println(fabs(-2.25));
  Serial.println(floor(-2.5));
  Serial.println(ceil(2.1));
  Serial.println(fmod(10.5, 3));
  float big = 16777216.0;
  Serial.println(big + 1 == big ? "lost" : "kept");
  Serial.println(1.0 / 3.0, 8);
  float c = 25.5;
  float f = c * 9 / 5 + 32;
  Serial.println(f);
  Serial.println(isnan(sqrt(-1)));
  Serial.println(exp(1), 5);
  Serial.println(log(100) / log(10), 3);
}

void loop() {}
