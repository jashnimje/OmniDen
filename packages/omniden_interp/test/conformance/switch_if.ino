// if and else chains, and switch with fall-through and default.
void describe(int v) {
  switch (v) {
    case 0:
      Serial.println("zero");
      break;
    case 1:
    case 2:
      Serial.println("one or two");
      break;
    case 3:
      Serial.print("three then ");
    case 4:
      Serial.println("four");
      break;
    default:
      Serial.println("other");
  }
}

void grade(int score) {
  if (score >= 90) {
    Serial.println('A');
  } else if (score >= 80) {
    Serial.println('B');
  } else if (score >= 70) {
    Serial.println('C');
  } else {
    Serial.println('F');
  }
}

void setup() {
  Serial.begin(115200);
  for (int i = 0; i <= 5; i++) describe(i);
  describe(-1);
  grade(95);
  grade(85);
  grade(71);
  grade(12);
  char cmd = 'b';
  switch (cmd) {
    case 'a': Serial.println("alpha"); break;
    case 'b': Serial.println("bravo"); break;
  }
  int total = 0;
  for (int i = 0; i < 6; i++) {
    switch (i % 3) {
      case 0: total += 1; break;
      case 1: total += 10; continue;
      default: total += 100;
    }
    total += 1000;
  }
  Serial.println(total);
}

void loop() {}
