// random() with a seed follows avr-libc's generator.
void setup() {
  Serial.begin(115200);
  randomSeed(42);
  for (int i = 0; i < 5; i++) {
    Serial.print(random(100));
    Serial.print(' ');
  }
  Serial.println();
  for (int i = 0; i < 3; i++) {
    Serial.print(random(10, 20));
    Serial.print(' ');
  }
  Serial.println();
  Serial.println(random(5, 5));
  Serial.println(random(0));
  long r = random(1000);
  Serial.println(r >= 0 && r < 1000 ? "in range" : "out of range");
}

void loop() {}
