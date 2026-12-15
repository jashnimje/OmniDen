// Elapsed time with unsigned subtraction survives the millis() wraparound.
unsigned long elapsed(unsigned long now, unsigned long then) { return now - then; }

void setup() {
  Serial.begin(115200);
  unsigned long before = 4294967000UL;
  unsigned long after = 500;
  Serial.println(elapsed(after, before));
  Serial.println(after - before >= 700 ? "due" : "not due");
  long signedDiff = (long)(after - before);
  Serial.println(signedDiff);
  unsigned long start = millis();
  delay(250);
  unsigned long took = millis() - start;
  Serial.println(took >= 250 && took < 260 ? "about 250" : "wrong");
  unsigned long us = micros();
  delayMicroseconds(1000);
  Serial.println(micros() - us >= 1000 ? "waited" : "early");
  unsigned int wrap16 = 65000;
  wrap16 += 1000;
  Serial.println(wrap16);
  unsigned long seconds = 3725;
  Serial.print(seconds / 3600);
  Serial.print(':');
  Serial.print((seconds / 60) % 60);
  Serial.print(':');
  Serial.println(seconds % 60);
}

void loop() {}
