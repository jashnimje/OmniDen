// Casts between integer widths and between floats and integers.
void setup() {
  Serial.begin(115200);
  Serial.println((int)3.99);
  Serial.println((int)-3.99);
  Serial.println((byte)300);
  Serial.println((int8_t)200);
  Serial.println((unsigned int)-1);
  Serial.println((unsigned long)-1);
  Serial.println((long)(30000 * 2));
  Serial.println((long)30000 * 2);
  Serial.println((char)65);
  Serial.println((int)'z');
  Serial.println((uint16_t)70000L);
  Serial.println((int16_t)40000L);
  float f = 2.5;
  Serial.println((long)(f * 1000));
  Serial.println(int(7.9));
  Serial.println(byte(513));
  Serial.println(static_cast<int>(-0.5));
  double d = 1e10;
  Serial.println((long)(d / 1e5));
  Serial.println((bool)7);
  Serial.println((float)1 / 3, 6);
}

void loop() {}
