// Shifts follow the promoted type of the left operand.
void setup() {
  Serial.begin(115200);
  Serial.println(1 << 14);
  Serial.println(1 << 15);
  Serial.println(1L << 20);
  Serial.println(1UL << 31);
  int n = -16;
  Serial.println(n >> 2);
  unsigned int un = 0xFF00;
  Serial.println(un >> 4);
  uint8_t b = 0x81;
  Serial.println(b << 1);
  uint8_t c = b << 1;
  Serial.println(c);
  Serial.println(b >> 7);
  long big = 0x12345678L;
  Serial.println(big >> 16, HEX);
  Serial.println((unsigned long)big << 4, HEX);
  int k = 3;
  Serial.println(5 << k);
  Serial.println((byte)(0xF0 >> k));
}

void loop() {}
