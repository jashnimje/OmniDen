// Literal types and sizeof follow the board's widths.
struct Mixed {
  char c;
  long l;
  byte b;
};

void setup() {
  Serial.begin(115200);
  Serial.println(sizeof(int));
  Serial.println(sizeof(long));
  Serial.println(sizeof(long long));
  Serial.println(sizeof(float));
  Serial.println(sizeof(double));
  Serial.println(sizeof(char *));
  Serial.println(sizeof(bool));
  Serial.println(sizeof(Mixed));
  Serial.println(sizeof(40000));
  Serial.println(sizeof(0xFFFF));
  Serial.println(sizeof('a'));
  Serial.println(sizeof(1.5f));
  Serial.println(sizeof(1.5));
  int arr[7];
  Serial.println(sizeof(arr));
  Serial.println(sizeof(arr) / sizeof(arr[0]));
  Serial.println(sizeof("hello"));
  Serial.println(0x7FFF + 1);
  Serial.println(0xFFFF + 1);
  Serial.println(40000 + 1);
  Serial.println(010 + 0b101);
  Serial.println('a' + 'b');
  Serial.println(1000000 / 3);
}

void loop() {}
