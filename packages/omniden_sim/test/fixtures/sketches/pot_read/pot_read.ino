// A knob's wiper on A0: print the reading every 100 ms.
void setup() {
  Serial.begin(115200);
}

void loop() {
  Serial.print("A0=");
  Serial.println(analogRead(A0));
  delay(100);
}
