---
id: esp32-14
track: esp32
number: 14
title: A sensor station
board: esp32
goal: Build a station that reads temperature, humidity and pressure, shows them on an OLED, publishes them over MQTT and keeps going when Wi-Fi or the broker drops.
parts:
  - {name: BME280 sensor board, kind: bme280}
  - {name: 0.96 inch SSD1306 OLED, kind: ssd1306}
datasheet: BME280 datasheet, "Sensor modes" (forced and normal mode) and the table of typical currents; SSD1306 datasheet, the I2C interface section.
check:
  kind: mqtt
  run_ms: 5000
  topic: den/station/+
  samples: 4
  contains: [online, "23.4", "51", "1008.5"]
  prompt: >-
    Open the serial monitor at 115200 baud and watch the den/station topics
    on the broker. The station says online, then sends the temperature, the
    humidity and the pressure every 10 seconds, and the OLED shows the first
    two.
quiz:
  - question: bme.begin() returns false. What should the sketch do?
    choices:
      - Carry on, the readings will come later
      - Stop and say why, so nobody trusts readings from a sensor that is not answering
      - Restart the board every second
    answer: 1
    why: A sensor that does not answer gives nonsense numbers. Saying "No BME280 at 0x76" points straight at the wiring or the address.
  - question: The BME280 and the OLED share IO21 and IO22. How can both work on two wires?
    choices:
      - They take turns by time
      - Each has its own I2C address, 0x76 and 0x3C, and only answers to its own
      - The second one is ignored
    answer: 1
    why: I2C is a bus. The board starts every message with the address it is for, and only the part with that address answers.
  - question: Why does the station also publish online, with a last will of offline?
    choices:
      - So a listener can tell a station that stopped from a room where nothing changed
      - Because MQTT needs it to connect
      - To make the readings arrive faster
    answer: 0
    why: The broker keeps the retained online, and publishes the offline will itself when the station drops off without saying goodbye, so anyone watching knows the readings are stale.
---

## Learn

This lesson puts the track together into one device you would leave running: a **sensor station**. It reads the air with a BME280, shows it on an OLED, and publishes it over MQTT for the home to use. It joins the network it saved in lesson 6, uses the broker from lesson 8, and keeps both up on its own.

The **BME280** measures temperature, humidity and air pressure. Its breakout board has its own regulator and 10 kOhm pull-ups on SDA and SCL, and it answers on I2C at 0x76 (or 0x77 with its address pad changed). It works out each reading from raw numbers with calibration values stored in the chip, and the library does that sum for you. Air pressure is in pascals: about 101,325 Pa at sea level, which is 1013.25 hectopascals (hPa), the unit weather maps use.

The **OLED** is a 128 by 64 pixel screen with an SSD1306 controller, on I2C at 0x3C. Its library draws into a copy of the screen in the ESP32's RAM, 1,024 bytes (128 x 64 pixels, 8 to a byte), and `display()` sends the whole copy over I2C at once. Text size 1 letters are 6 by 8 pixels, so 21 fit on a line. Size 2 doubles them.

Both parts sit on the same two wires. The ESP32's I2C pins are IO21 (SDA) and IO22 (SCL), and each message starts with the address it is for, so each part answers only to its own. Both run on 3.3 V here, so nothing needs a level shifter.

### Scene: i2c (address: 0x76, rw: read)

The start, then 0x76 and the read bit, then the BME280 pulls SDA low to answer, the ack. The OLED at 0x3C hears the same address and stays quiet. Switch the ack off: that silence is what `bme.begin()` sees when nothing answers at 0x76.

### Scene: mqtt (topic: den/station/temperature, payload: 23.4)

Each reading goes to the broker once, on a topic of its own, and the broker hands it to whoever subscribed: a phone to the temperature alone, a hub to everything under `den/`.

Three timers run in `loop()`, none of them with `delay()`: the screen every 2 seconds, MQTT every 10, and a retry when Wi-Fi or the broker has dropped. The loop keeps coming round, so a reconnect never freezes the screen, and an update from lesson 13 could still get in.

### Good practice

- Check every call that can fail, `bme.begin()` and `oled.begin()` here, and say which part did not answer rather than run on with nonsense.
- Keep I2C wires short, under about 30 cm on a breadboard, and know which boards already carry pull-ups: two or three modules with 10 kOhm each are fine together.
- Send readings on a timer or when they change by a set step, not on every pass of `loop()`, so the broker and the network are not flooded.
- Retry Wi-Fi and the broker on a timer of their own, and keep reading and showing in between.
- Add up what every part takes from 3V3 before adding one more: the OLED takes up to about 20 mA with many pixels lit, the BME280 under 1 mA, and the ESP32 itself up to about 240 mA in Wi-Fi bursts.

### The deeper idea

The **last will** is a message the broker keeps for the station and publishes for it if the station disappears without saying goodbye, such as when its power is pulled. The station connects with a will of `offline` on `den/station/online`, then publishes `online` there itself, both retained. Anyone who subscribes later sees which one is true now.

The readings are **retained** too, so a screen that comes on in the night shows the last temperature at once, rather than waiting up to 10 seconds for the next one.

The BME280 warms itself a little while it measures, and the ESP32 beside it warms it more. Keep it a few centimetres from the board, on its wires, or the temperature reads a degree or two high.

## Wire

- BME280 VCC -> 3V3. BME280 GND -> GND.
- OLED VCC -> 3V3. OLED GND -> GND.
- BME280 SDA and OLED SDA -> IO21.
- BME280 SCL and OLED SCL -> IO22.

### Scene: pinout

IO21 and IO22, the I2C pins, are lit with 3V3 and GND.

Check the order of the pins printed on each board before wiring: OLED boards come with VCC and GND either way round. The two SDA pins share one breadboard strip and the two SCL pins another, so each bus line is one net. The station takes about 20 mA more from the 3.3 V supply than the board alone, well inside what its regulator gives.

## Code

```cpp
if (!bme.begin(BME_ADDRESS)) stop("No BME280 at 0x76: check SDA, SCL and power");
if (!oled.begin(SSD1306_SWITCHCAPVCC, OLED_ADDRESS)) stop("No OLED at 0x3C");
```

Each `begin()` talks to its part and returns false when nothing answers. `stop()` prints why and waits there, rather than send readings nobody should trust.

```cpp
if (WiFi.status() != WL_CONNECTED) {
  if (millis() - wifiTriedMs >= WIFI_RETRY_MS) {
    wifiTriedMs = millis();
    WiFi.begin();
  }
  return;
}
```

`stayConnected()` runs every pass of `loop()` but only tries again once its timer is up: Wi-Fi every 15 seconds, the broker every 5. In between it returns at once.

```cpp
if (mqtt.connect(CLIENT_ID, ONLINE_TOPIC, 1, true, "offline")) {
  mqtt.publish(ONLINE_TOPIC, "online", true);
```

The connect carries the last will: its topic, its quality of service, retained, and its text.

```cpp
snprintf(text, sizeof text, "%.1f", t);
mqtt.publish("den/station/temperature", text, true);
```

MQTT carries text, so each reading is written into a small fixed array first, as lesson 19 of the Uno track did, with one decimal for the temperature. Each reading has a topic of its own, so a listener can take just the one it wants.

## Simulate

Run it. The OLED shows `23.4 C` and `51 %` in big letters, and the serial monitor says `Broker joined` and then `Sent 23.4 C, 51 %, 1008.5 hPa`. Drag the BME280's temperature control and watch the OLED follow within 2 seconds, and the next message carry it. Take out the SDA wire and run it again: the sketch stops with `No BME280 at 0x76`.

The simulator's timing and Wi-Fi are simulated. The check watches the broker for `online` and the three readings, 23.4, 51 and 1008.5, within 5 seconds.

## Build

Install the BME280 library and the SSD1306 library with its graphics library in the library manager. Wire the two boards, flash the lesson and open the serial monitor at 115200 baud. The board joins the network it saved in lesson 6 and the broker from lesson 8: change `MQTT_HOST` if yours has another name.

- If it stops with `No BME280 at 0x76`, check SDA and SCL, then try 0x77: some boards come with the other address.
- If the OLED stays dark but the readings arrive, check its VCC and GND are not swapped, and try 0x3D.
- If it prints `Broker said -2`, the board cannot reach the broker: check the name and that the broker runs.
- If the temperature reads high, move the BME280 away from the board on longer wires.

## Try it

Three ways to make the station more useful: more on its screen, smarter sending, and a page for anything that does not speak MQTT.

## Done

You built a station that reads, shows and publishes, checks every part it relies on, and rejoins Wi-Fi and the broker on its own without freezing. That finishes the ESP32 track. The S3 and C3 track shows what changes on the newer chips, and the parts track takes each sensor in depth.
