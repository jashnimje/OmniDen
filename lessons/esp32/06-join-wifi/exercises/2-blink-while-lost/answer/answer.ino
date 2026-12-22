// ESP32 lesson 06, exercise 2: blink the LED while Wi-Fi is lost.
//
// Wiring:
//   IO23 -> 220 Ohm resistor -> green LED long leg; LED short leg -> GND
//
// The first time, the board opens its own network, Den-Setup. Join it
// from a phone, pick the home network and type its password. The chip
// keeps them in its flash, so they are never in this sketch.

#include <WiFi.h>
#include <WiFiManager.h>

const int LED_PIN = 23;
const char *SETUP_NAME = "Den-Setup";
const char *SETUP_PASSWORD = "den-setup-1";
const int SETUP_TIMEOUT_S = 180;
const unsigned long FIRST_WAIT_MS = 5000;
const unsigned long LONGEST_WAIT_MS = 60000;
const unsigned long BLINK_MS = 250;

WiFiManager wifiManager;
bool joined = false;
unsigned long waitMs = FIRST_WAIT_MS;
unsigned long lastTryMs = 0;

void sayJoined() {
  Serial.printf("Joined %s\n", WiFi.SSID().c_str());
  Serial.print("IP: ");
  Serial.println(WiFi.localIP());
  Serial.printf("Signal: %d dBm\n", WiFi.RSSI());
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  WiFi.mode(WIFI_STA);
  wifiManager.setConfigPortalTimeout(SETUP_TIMEOUT_S);
  Serial.printf("Joining Wi-Fi, or opening the setup network %s\n", SETUP_NAME);
  // Joins the network the chip remembers. With none, or one that does not
  // answer, it opens Den-Setup until a network is picked.
  if (!wifiManager.autoConnect(SETUP_NAME, SETUP_PASSWORD)) {
    Serial.println("No network picked, restarting");
    ESP.restart();
  }
  joined = true;
  sayJoined();
}

// "drop" leaves the network, as a router restarting would.
void readCommand() {
  if (!Serial.available()) return;
  String command = Serial.readStringUntil('\n');
  command.trim();
  if (command == "drop") {
    WiFi.disconnect();
  }
}

void loop() {
  readCommand();
  bool connected = WiFi.status() == WL_CONNECTED;
  // Steady while joined, blinking while lost, so the LED says which.
  bool blinkOn = (millis() / BLINK_MS) % 2 == 0;
  digitalWrite(LED_PIN, connected || blinkOn ? HIGH : LOW);

  if (connected && !joined) {
    joined = true;
    waitMs = FIRST_WAIT_MS;
    Serial.print("Back on Wi-Fi. ");
    sayJoined();
  } else if (!connected && joined) {
    joined = false;
    lastTryMs = millis();
    Serial.printf("Wi-Fi lost, next try in %lu s\n", waitMs / 1000);
  } else if (!connected && millis() - lastTryMs >= waitMs) {
    // Rejoin the remembered network, and wait twice as long before the
    // next try, up to a minute.
    Serial.println("Rejoining");
    WiFi.begin();
    lastTryMs = millis();
    waitMs = min(waitMs * 2, LONGEST_WAIT_MS);
  }
  delay(10);
}
