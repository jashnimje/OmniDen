// Integer promotion and the usual arithmetic conversions.
void setup() {
  Serial.begin(115200);
  uint8_t x = 200, y = 100;
  Serial.println(x + y);
  uint8_t z = x + y;
  Serial.println(z);
  char c = 'A';
  Serial.println(c + 1);
  Serial.println((char)(c + 1));
  int neg = -1;
  unsigned int one = 1;
  Serial.println(neg < one ? "less" : "not less");
  long ln = -1;
  Serial.println(ln < one ? "less" : "not less");
  unsigned long ulOne = 1;
  Serial.println(ln < ulOne ? "less" : "not less");
  int i = -5;
  unsigned int ui = 3;
  Serial.println(i + ui);
  Serial.println(i / ui);
  short sh = -2;
  Serial.println(sh * 3);
  bool t = true;
  Serial.println(t + t);
  uint16_t big = 65535;
  Serial.println(big + 1);
  Serial.println((uint16_t)(big + 1));
}

void loop() {}
