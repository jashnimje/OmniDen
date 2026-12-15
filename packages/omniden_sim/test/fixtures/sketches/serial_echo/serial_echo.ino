// Says hello, then echoes what it gets back in capitals.
void setup() {
  Serial.begin(9600);
  Serial.println("hello from the uno");
}

void loop() {
  if (Serial.available() > 0) {
    char c = Serial.read();
    Serial.write(toupper(c));
  }
}
