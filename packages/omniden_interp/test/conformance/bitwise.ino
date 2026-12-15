// Bitwise operators and the core bit macros.
void setup() {
  Serial.begin(115200);
  byte a = 0b10101100;
  byte b = 0b01100110;
  Serial.println(a & b, BIN);
  Serial.println(a | b, BIN);
  Serial.println(a ^ b, BIN);
  Serial.println(~a);
  Serial.println((byte)~a, BIN);
  int flags = 0;
  bitSet(flags, 3);
  bitSet(flags, 0);
  Serial.println(flags);
  bitClear(flags, 3);
  Serial.println(flags);
  bitWrite(flags, 5, 1);
  Serial.println(flags);
  Serial.println(bitRead(flags, 5));
  Serial.println(bitRead(flags, 4));
  unsigned int w = 0xBEEF;
  Serial.println(highByte(w), HEX);
  Serial.println(lowByte(w), HEX);
  Serial.println(bit(4));
  Serial.println(word(0x12, 0x34), HEX);
  Serial.println(~0, HEX);
}

void loop() {}
