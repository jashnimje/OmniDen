// Serial.print in DEC, HEX, OCT and BIN for each kind of integer.
void setup() {
  Serial.begin(115200);
  int n = 200;
  Serial.println(n, DEC);
  Serial.println(n, HEX);
  Serial.println(n, OCT);
  Serial.println(n, BIN);
  int neg = -2;
  Serial.println(neg, HEX);
  Serial.println(neg, DEC);
  byte b = 0x0F;
  Serial.println(b);
  Serial.println(b, HEX);
  Serial.println(b, BIN);
  char c = 'Z';
  Serial.println(c);
  Serial.println(c, DEC);
  long l = -123456L;
  Serial.println(l);
  Serial.println(l, HEX);
  unsigned long ul = 3000000000UL;
  Serial.println(ul);
  Serial.println(ul, HEX);
  int8_t small = -5;
  Serial.println(small);
  Serial.println(small, HEX);
  Serial.print("a");
  Serial.print(1);
  Serial.print(' ');
  Serial.print(2.5);
  Serial.println();
  Serial.write(65);
  Serial.write("BC");
  Serial.println();
  bool flag = true;
  Serial.println(flag);
  size_t written = Serial.print("12345");
  Serial.println();
  Serial.println(written);
  Serial.println(F("from flash"));
}

void loop() {}
