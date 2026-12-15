// Reading Serial: bytes, whole numbers and lines. The test sends "7x12 45\nhi\n".
void setup() {
  Serial.begin(115200);
  while (!Serial.available()) {
  }
  char c = Serial.read();
  Serial.print("first: ");
  Serial.println(c);
  Serial.print("peek: ");
  Serial.println((char)Serial.peek());
  Serial.read();
  long a = Serial.parseInt();
  long b = Serial.parseInt();
  Serial.print("sum: ");
  Serial.println(a + b);
  Serial.read();
  String line = Serial.readStringUntil('\n');
  Serial.print("line: ");
  Serial.println(line);
  Serial.print("left: ");
  Serial.println(Serial.available());
}

void loop() {}
