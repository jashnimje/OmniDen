// Lesson 09, exercise 3: a light sensor divider says dark or bright.
//
// Wiring:
//   5V -> light sensor -> middle -> 10 kOhm -> GND
//   middle -> A0

const int SENSE_PIN = A0;
const float DARK_VOLTS = 2.5;
const unsigned long READ_MS = 100;

unsigned long lastRead = 0;
bool started = false;
bool wasDark = false;

void setup() {
  Serial.begin(9600);
}

void loop() {
  unsigned long now = millis();
  if (now - lastRead >= READ_MS) {
    lastRead = now;
    float volts = analogRead(SENSE_PIN) * 5.0 / 1024.0;
    // Less light, more resistance on top, less voltage at A0.
    bool dark = volts < DARK_VOLTS;
    if (!started || dark != wasDark) {
      Serial.println(dark ? "dark" : "bright");
      wasDark = dark;
      started = true;
    }
  }
}
