// sprintf with the board's printf. AVR's printf has no %f and prints ?.
void setup() {
  Serial.begin(115200);
  char buf[40];
  sprintf(buf, "[%d] [%5d] [%-5d] [%05d]", 42, 42, 42, 42);
  Serial.println(buf);
  sprintf(buf, "%x %X %o %u", 255, 255, 8, 40000u);
  Serial.println(buf);
  sprintf(buf, "%ld %lu", 100000L, 3000000000UL);
  Serial.println(buf);
  sprintf(buf, "%c%c%s%%", 'o', 'k', "!!");
  Serial.println(buf);
  sprintf(buf, "%.2f", 3.14159);
  Serial.println(buf);
  sprintf(buf, "%02d:%02d:%02d", 7, 5, 9);
  Serial.println(buf);
  int n = snprintf(buf, 6, "%s", "truncated");
  Serial.println(buf);
  Serial.println(n);
  sprintf(buf, "%+d %+d", 5, -5);
  Serial.println(buf);
  sprintf(buf, "%d", -32768);
  Serial.println(buf);
  char num[10];
  dtostrf(2.345, 8, 2, num);
  Serial.println(num);
}

void loop() {}
