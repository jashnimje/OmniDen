// A CPU-bound sketch for the speed benchmark: a CRC loop with serial,
// millis and a PWM pin, like a busy lesson sketch.
uint32_t crc = 0xFFFFFFFF;

void setup() {
  Serial.begin(115200);
  pinMode(13, OUTPUT);
  analogWrite(9, 128);
}

void loop() {
  for (uint16_t i = 0; i < 1000; i++) {
    crc ^= i;
    for (uint8_t k = 0; k < 8; k++) {
      crc = (crc >> 1) ^ (0xEDB88320UL & -(int32_t)(crc & 1));
    }
  }
  digitalWrite(13, !digitalRead(13));
  Serial.print(millis());
  Serial.print(' ');
  Serial.println(crc, HEX);
}
