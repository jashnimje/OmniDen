// Compound assignment computes in the promoted type, then stores back.
void setup() {
  Serial.begin(115200);
  uint8_t b = 200;
  b += 100;
  Serial.println(b);
  b *= 3;
  Serial.println(b);
  b -= 50;
  Serial.println(b);
  b /= 3;
  Serial.println(b);
  b <<= 3;
  Serial.println(b);
  int i = 1000;
  i *= 40;
  Serial.println(i);
  i %= 7;
  Serial.println(i);
  i |= 0x30;
  Serial.println(i);
  i &= 0x1F;
  Serial.println(i);
  i ^= 0xFF;
  Serial.println(i);
  i >>= 2;
  Serial.println(i);
  float f = 1.5;
  f *= 4;
  Serial.println(f);
  int k = 10;
  k += 2.7;
  Serial.println(k);
  long l = 100000L;
  l *= l;
  Serial.println(l);
  unsigned int u = 1;
  u -= 2;
  Serial.println(u);
}

void loop() {}
