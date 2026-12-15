// Lesson 05, exercise 3: a level command for the brightness.
//
// Wiring:
//   pin 9 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int LED_PIN = 9;
const int LINE_MAX = 16;
const char LEVEL_WORD[] = "level ";
const int LEVEL_WORD_LENGTH = 6;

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
  } else if (strncmp(command, LEVEL_WORD, LEVEL_WORD_LENGTH) == 0) {
    // The number starts right after "level ". atoi stops at the first
    // character that is not a digit.
    int level = constrain(atoi(command + LEVEL_WORD_LENGTH), 0, 255);
    analogWrite(LED_PIN, level);
    Serial.print("Level ");
    Serial.println(level);
  } else {
    Serial.print("Unknown command: ");
    Serial.println(command);
  }
}
