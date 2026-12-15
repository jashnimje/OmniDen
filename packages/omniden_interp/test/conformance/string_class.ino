// The core String class.
void setup() {
  Serial.begin(115200);
  String s = "Hello";
  s += ", ";
  s += "world";
  Serial.println(s);
  Serial.println(s.length());
  Serial.println(s.substring(7));
  Serial.println(s.substring(0, 5));
  Serial.println(s.indexOf('o'));
  Serial.println(s.lastIndexOf('o'));
  Serial.println(s.indexOf("xyz"));
  Serial.println(s.charAt(4));
  s.toUpperCase();
  Serial.println(s);
  s.replace("WORLD", "Den");
  Serial.println(s);
  String n = "  42  ";
  n.trim();
  Serial.println(n.toInt() + 1);
  String f = "3.75";
  Serial.println(f.toFloat() * 2);
  String num = String(255, HEX);
  Serial.println(num);
  Serial.println(String(5, BIN));
  Serial.println(String(3.14159, 3));
  Serial.println(String(-7));
  String combined = "a" + String(1) + 'b' + 2.5;
  Serial.println(combined);
  Serial.println(s == "HELLO, Den" ? "match" : "no match");
  Serial.println(String("abc") < String("abd"));
  Serial.println(s.startsWith("HELLO"));
  Serial.println(s.endsWith("Den"));
  String msg;
  for (int i = 0; i < 3; i++) msg += (char)('x' + i);
  Serial.println(msg);
  msg.setCharAt(1, 'Y');
  Serial.println(msg);
  msg.remove(0, 1);
  Serial.println(msg);
  Serial.println(msg.equalsIgnoreCase("YZ"));
  char buf[10];
  s.toCharArray(buf, 6);
  Serial.println(buf);
  Serial.println(strlen(s.c_str()));
  byte val = 7;
  String b2 = "v";
  b2 += val;
  Serial.println(b2);
}

void loop() {}
