// Overflow wraps at each board's width.
void setup() {
  Serial.begin(115200);
  int a = 30000;
  a += 10000;
  Serial.println(a);
  int b = 32767;
  b++;
  Serial.println(b);
  unsigned int u = 0;
  u--;
  Serial.println(u);
  long l = 2147483647L;
  l++;
  Serial.println(l);
  unsigned long ul = 4294967295UL;
  ul += 2;
  Serial.println(ul);
  uint8_t small = 250;
  small += 10;
  Serial.println(small);
  int8_t s8 = 127;
  s8++;
  Serial.println(s8);
  int16_t s16 = -32768;
  s16--;
  Serial.println(s16);
  int prod = 300 * 300;
  Serial.println(prod);
  long lp = 300L * 300;
  Serial.println(lp);
}

void loop() {}
