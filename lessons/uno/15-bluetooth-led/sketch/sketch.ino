// Lesson 15: a phone controls the LED over Bluetooth, through an HC-05.
//
// Wiring:
//   HC-05 VCC -> 5V, HC-05 GND -> GND
//   HC-05 TXD -> pin 10
//   pin 11 -> 1 kOhm -> HC-05 RXD; HC-05 RXD -> 2 kOhm -> GND
//   pin 9 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

#include <SoftwareSerial.h>

const int BT_RX_PIN = 10;  // hears the HC-05's TXD
const int BT_TX_PIN = 11;  // talks to the HC-05's RXD, through the divider
const int LED_PIN = 9;
// The HC-05 talks at 9600 baud until you change it in AT mode.
const long BT_BAUD = 9600;

// Pins 0 and 1 stay with USB, so uploads and the serial monitor still work.
SoftwareSerial bluetooth(BT_RX_PIN, BT_TX_PIN);

String bluetoothLine;
String usbLine;

// Says the same thing on both links, so the phone and the computer both see it.
void say(const char *text) {
  Serial.println(text);
  bluetooth.println(text);
}

void runCommand(String command) {
  command.trim();
  if (command == "on") {
    digitalWrite(LED_PIN, HIGH);
    say("LED on");
  } else if (command == "off") {
    digitalWrite(LED_PIN, LOW);
    say("LED off");
  } else if (command.length() > 0) {
    say("Send on or off.");
  }
}

// Collects characters until a newline, without waiting, so loop() can
// keep checking both links. True once a whole line is in.
bool readLine(Stream &link, String &line) {
  while (link.available() > 0) {
    char c = link.read();
    if (c == '\n') {
      return true;
    }
    line += c;
  }
  return false;
}

void setup() {
  pinMode(LED_PIN, OUTPUT);
  Serial.begin(9600);
  bluetooth.begin(BT_BAUD);
  say("Bluetooth LED ready.");
}

void loop() {
  if (readLine(bluetooth, bluetoothLine)) {
    runCommand(bluetoothLine);
    bluetoothLine = "";
  }
  // The serial monitor works too, which helps when the phone will not connect.
  if (readLine(Serial, usbLine)) {
    runCommand(usbLine);
    usbLine = "";
  }
}
