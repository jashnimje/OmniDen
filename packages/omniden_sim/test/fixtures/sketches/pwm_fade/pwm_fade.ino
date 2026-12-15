// PWM on pin 9: hold each duty for half a second and say which.
const int levels[] = {0, 64, 128, 192, 255};

void setup() {
  Serial.begin(115200);
  pinMode(9, OUTPUT);
}

void loop() {
  for (int i = 0; i < 5; i++) {
    analogWrite(9, levels[i]);
    Serial.print("duty ");
    Serial.println(levels[i]);
    delay(500);
  }
}
