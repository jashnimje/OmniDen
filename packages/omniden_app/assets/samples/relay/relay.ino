// Relay switch
//
// Switches a relay on and off every five seconds, or on command: send 1
// or 0 from the serial monitor. Many one channel relay modules switch on
// when their IN pin is pulled LOW, so RELAY_ACTIVE_LOW flips the logic.

#if defined(ARDUINO_ARCH_ESP32)
const int RELAY_PIN = 27;  // IO27
#elif defined(ESP8266)
const int RELAY_PIN = D5;  // GPIO 14
#elif defined(ARDUINO_ARCH_RP2040)
const int RELAY_PIN = 15;  // GP15, header pin 20
#elif defined(ARDUINO_AVR_UNO)
const int RELAY_PIN = 2;
#else
#error "Add the relay pin for this board"
#endif

// Most 5 V modules switch on when IN is LOW, and their input pulls IN
// up to 5 V, more than a 3.3 V pin takes. So on a 3.3 V board the pin
// drives an NPN transistor whose collector pulls IN low: the relay is on
// while the pin is HIGH. Set this to false too for a solid state relay
// that switches on when IN is HIGH.
#if defined(ARDUINO_AVR_UNO)
const bool RELAY_ACTIVE_LOW = true;
#else
const bool RELAY_ACTIVE_LOW = false;
#endif
const unsigned long TOGGLE_MS = 5000;

bool relayOn = false;
unsigned long lastToggleMs = 0;

void setRelay(bool on) {
  relayOn = on;
  digitalWrite(RELAY_PIN, on != RELAY_ACTIVE_LOW ? HIGH : LOW);
  Serial.print("relay: ");
  Serial.println(on ? 1 : 0);
}

void setup() {
  Serial.begin(115200);
  pinMode(RELAY_PIN, OUTPUT);
  setRelay(false);
}

void loop() {
  if (Serial.available()) {
    char c = Serial.read();
    if (c == '1' || c == '0') {
      setRelay(c == '1');
      lastToggleMs = millis();
    }
  }
  if (millis() - lastToggleMs >= TOGGLE_MS) {
    lastToggleMs = millis();
    setRelay(!relayOn);
  }
}
