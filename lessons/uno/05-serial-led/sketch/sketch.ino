// Lesson 05: control the LED from the serial monitor with "on" and "off".
//
// Wiring:
//   pin 9 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// Set the serial monitor to 9600 baud and to send a newline at the end.

const int LED_PIN = 9;
const int LINE_MAX = 16;

// One spare byte for the '\0' that marks where the text ends.
char line[LINE_MAX + 1];
int lineLength = 0;

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  Serial.println("Type on or off.");
}

void loop() {
  // Characters arrive one at a time, so a command is built up across
  // several passes of loop() until its newline comes in.
  while (Serial.available() > 0) {
    char c = Serial.read();
    if (c == '\r') {
      continue;  // some monitors send \r\n; the \n alone ends the line
    }
    if (c == '\n') {
      line[lineLength] = '\0';
      runCommand(line);
      lineLength = 0;
    } else if (lineLength < LINE_MAX) {
      line[lineLength] = c;
      lineLength++;
    }
  }
}

void runCommand(const char *command) {
  // strcmp gives 0 when the two texts are the same.
  if (strcmp(command, "on") == 0) {
    digitalWrite(LED_PIN, HIGH);
    Serial.println("LED on");
  } else if (strcmp(command, "off") == 0) {
    digitalWrite(LED_PIN, LOW);
    Serial.println("LED off");
  } else {
    Serial.print("Unknown command: ");
    Serial.println(command);
  }
}
