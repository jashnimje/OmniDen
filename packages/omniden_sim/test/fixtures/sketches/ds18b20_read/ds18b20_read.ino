// DS18B20 sensors on pin 4, read with the OneWire and DallasTemperature
// libraries: how many there are, each one's address, and its temperature.
#include <OneWire.h>
#include <DallasTemperature.h>

OneWire wire(4);
DallasTemperature sensors(&wire);

void printAddress(DeviceAddress a) {
  for (int i = 0; i < 8; i++) {
    if (a[i] < 16) Serial.print('0');
    Serial.print(a[i], HEX);
  }
}

void setup() {
  Serial.begin(115200);
  sensors.begin();
  Serial.print("Found ");
  Serial.println(sensors.getDeviceCount());
  Serial.print("Parasite ");
  Serial.println(sensors.isParasitePowerMode() ? "yes" : "no");
}

void loop() {
  unsigned long start = millis();
  sensors.requestTemperatures();
  Serial.print("Took ");
  Serial.println(millis() - start);
  for (int i = 0; i < sensors.getDeviceCount(); i++) {
    DeviceAddress a;
    sensors.getAddress(a, i);
    printAddress(a);
    Serial.print(" T=");
    Serial.println(sensors.getTempC(a), 2);
  }
  delay(200);
}
