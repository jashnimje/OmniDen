// PROGMEM data and the pgm_read helpers, read as normal memory.
const byte table[] PROGMEM = {10, 20, 30, 40};
const int big[] PROGMEM = {1000, -2000, 30000};
const char message[] PROGMEM = "stored in flash";

void setup() {
  Serial.begin(115200);
  int sum = 0;
  for (int i = 0; i < 4; i++) sum += pgm_read_byte(&table[i]);
  Serial.println(sum);
  Serial.println((int)pgm_read_word(&big[1]));
  Serial.println(pgm_read_word(big + 2));
  char buf[20];
  strcpy_P(buf, message);
  Serial.println(buf);
  Serial.println(strlen_P(message));
  Serial.println(F("F() text"));
  Serial.print(F("count: "));
  Serial.println(sum / 10);
}

void loop() {}
