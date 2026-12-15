// C strings in char arrays and the string functions.
void setup() {
  Serial.begin(115200);
  char name[16] = "Omni";
  Serial.println(name);
  Serial.println(strlen(name));
  strcat(name, " Den");
  Serial.println(name);
  Serial.println(sizeof(name));
  char copy[16];
  strcpy(copy, name);
  copy[0] = 'o';
  Serial.println(copy);
  Serial.println(strcmp(name, copy) < 0 ? "name first" : "copy first");
  Serial.println(strncmp(name, "Omni", 4) == 0);
  const char *found = strchr(name, 'D');
  Serial.println(found);
  Serial.println(strstr(name, "ni D"));
  char digits[] = "12345";
  int value = 0;
  for (int i = 0; digits[i] != '\0'; i++) value = value * 10 + (digits[i] - '0');
  Serial.println(value + 1);
  Serial.println(atoi("-42") * 2);
  Serial.println(atol("123456") + 1);
  char buf[8];
  itoa(255, buf, 16);
  Serial.println(buf);
  char letters[4] = {'a', 'b', 'c', 0};
  for (char *p = letters; *p; p++) *p = toupper(*p);
  Serial.println(letters);
  char small[6];
  strncpy(small, "abcdefgh", 5);
  small[5] = 0;
  Serial.println(small);
  memset(small, '-', 3);
  Serial.println(small);
}

void loop() {}
