// ESP32 lesson 09, exercise 2: notify only while a phone is connected.
//
// Wiring:
//   IO33 -> button -> GND
//   IO23 -> 68 Ohm resistor -> blue LED long leg; LED short leg -> GND
//
// The board advertises as "Den Button". A phone connects, writes "1" or
// "0" to the LED characteristic, and gets a notification on the button
// characteristic each time the button goes down or up.

#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

const int BUTTON_PIN = 33;
const int LED_PIN = 23;
const char *DEVICE_NAME = "Den Button";
const unsigned long DEBOUNCE_MS = 50;

// Made up once for this board; the phone looks for these.
#define SERVICE_UUID "4fafc201-1fb5-459e-8fcc-c5c9c331914b"
#define LED_UUID "beb5483e-36e1-4688-b7f5-ea07361b26a8"
#define BUTTON_UUID "beb5483f-36e1-4688-b7f5-ea07361b26a8"

BLECharacteristic *buttonCharacteristic;
bool phoneConnected = false;
int stableButton = HIGH;
int lastButton = HIGH;
unsigned long buttonChangedMs = 0;

class ServerEvents : public BLEServerCallbacks {
  void onConnect(BLEServer *server) {
    phoneConnected = true;
    Serial.println("Phone connected");
  }
  void onDisconnect(BLEServer *server) {
    phoneConnected = false;
    Serial.println("Phone left, advertising again");
    BLEDevice::startAdvertising();
  }
};

// The phone wrote to the LED characteristic.
class LedEvents : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic *characteristic) {
    String value = characteristic->getValue();
    bool on = value == "1";
    digitalWrite(LED_PIN, on ? HIGH : LOW);
    Serial.printf("LED %s\n", on ? "on" : "off");
  }
};

// The button's new level once it has held for DEBOUNCE_MS, else -1.
int buttonChange() {
  int reading = digitalRead(BUTTON_PIN);
  if (reading != lastButton) {
    lastButton = reading;
    buttonChangedMs = millis();
  }
  if (millis() - buttonChangedMs >= DEBOUNCE_MS && reading != stableButton) {
    stableButton = reading;
    return stableButton;
  }
  return -1;
}

void setup() {
  Serial.begin(115200);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  pinMode(LED_PIN, OUTPUT);

  BLEDevice::init(DEVICE_NAME);
  BLEServer *server = BLEDevice::createServer();
  server->setCallbacks(new ServerEvents());
  BLEService *service = server->createService(SERVICE_UUID);

  BLECharacteristic *led = service->createCharacteristic(
      LED_UUID,
      BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_WRITE);
  led->setCallbacks(new LedEvents());
  led->setValue("0");

  buttonCharacteristic = service->createCharacteristic(
      BUTTON_UUID,
      BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY);
  // The descriptor a phone writes to switch notifications on.
  buttonCharacteristic->addDescriptor(new BLE2902());
  buttonCharacteristic->setValue("up");

  service->start();
  BLEAdvertising *advertising = BLEDevice::getAdvertising();
  advertising->addServiceUUID(SERVICE_UUID);
  BLEDevice::startAdvertising();
  Serial.printf("Advertising as %s\n", DEVICE_NAME);
}

void loop() {
  int level = buttonChange();
  if (level != -1) {
    const char *words = level == LOW ? "down" : "up";
    buttonCharacteristic->setValue(words);
    // With nobody listening, sending only spends radio time and current.
    if (phoneConnected) {
      buttonCharacteristic->notify();
      Serial.printf("Button %s\n", words);
    } else {
      Serial.printf("No phone, button %s not sent\n", words);
    }
  }
  delay(5);
}
