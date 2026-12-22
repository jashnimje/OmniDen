---
id: esp32-09
track: esp32
number: 9
title: Bluetooth LE, a phone talks to the board
plan: 28
board: esp32
goal: Make the ESP32 a Bluetooth LE device that advertises its name, lets a phone switch its LED by writing a characteristic, and notifies the phone each time its button goes down or up.
parts:
  - {name: Push button, kind: button}
  - {name: Blue LED, kind: led}
  - {name: 68 Ohm resistor, kind: resistor}
datasheet: ESP32 datasheet, "Bluetooth LE" in the functional description, and the Bluetooth Core Specification's overview of the Generic Attribute Profile (GATT).
check:
  kind: serial
  run_ms: 2000
  steps:
    - {at_ms: 800, press: btn}
    - {at_ms: 1100, release: btn}
  lines: ["Advertising as Den Button", "Button down", "Button up"]
  prompt: >-
    Open the serial monitor at 115200 baud. On a phone, open a Bluetooth LE
    explorer app, connect to Den Button, switch on notifications on the
    button characteristic and press the button: the phone gets down, then
    up. Write 1 to the LED characteristic and the LED lights.
quiz:
  - question: How does a phone learn that the button was pressed, without asking again and again?
    choices:
      - It reads the button characteristic every second
      - The board notifies it, once the phone has switched notifications on
      - The board sends it a text message
    answer: 1
    why: A characteristic with the notify property pushes each new value to a connected phone that has written to its 2902 descriptor. The phone does not poll.
  - question: What is a characteristic?
    choices:
      - A named value on the board, with a UUID, that a phone can read, write or be notified of
      - The board's Bluetooth name
      - A kind of Bluetooth radio
    answer: 0
    why: The board's GATT server holds services, and each service holds characteristics. Each has a UUID and says whether it can be read, written or notified.
  - question: A blue LED drops about 2.9 V. Why does it get a 68 Ohm resistor here, not 220 Ohm?
    choices:
      - Blue LEDs need more current than red ones
      - On 3.3 V only about 0.4 V is left for the resistor, so 220 Ohm would let through only about 1.5 mA
      - 68 Ohm protects the pin better
    answer: 1
    why: (3.3 V - 2.9 V) / (68 + 33 + 15 Ohm) = 3.4 mA, enough to see. With 220 Ohm it is 0.4 / 268 = 1.5 mA, and the LED is dim.
---

## Learn

Wi-Fi needs a router and a home network. **Bluetooth LE** (Low Energy) needs neither: a phone talks to the board straight across the room. The Uno needed an HC-05 module for Bluetooth in lesson 15. The ESP32 has Bluetooth LE built into the same radio as Wi-Fi.

Bluetooth LE works in two stages. First the board **advertises**: several times a second it sends a short packet with its name and what it offers, to anyone listening. A phone's scan lists it. Then a phone **connects**, and the board acts as a **GATT server**, a small table of values the phone can use:

- A **service** groups related values. This board has one.
- A **characteristic** is one value in it, with **properties** that say what the phone may do: read it, write it, or be **notified** when it changes.
- Each service and characteristic has a **UUID**, a 128-bit number written as 32 hex digits, that the phone looks for. Standard ones (heart rate, battery level) have short official numbers. A made-up device like this one picks random UUIDs once and keeps them.

### Scene: gatt

This board's own table, from a run of the lesson: one service with its two characteristics, and what a phone may do with each.

### Scene: ble (name: Den Button, value: 1)

Top to bottom: the board advertises Den Button over and over, a phone connects, writes `1`, and the board notifies the phone. In this lesson the write goes to one characteristic and the notifications come from another:

- The LED one can be written: the phone writes `1` or `0`, and `onWrite()` switches the LED.
- The button one can be read and notifies: each time the button changes, the board sets its value to `down` or `up` and calls `notify()`, and the phone gets the new value at once.

A phone only gets notifications after it switches them on, by writing to the characteristic's **2902 descriptor**, which is why the sketch adds one.

### Good practice

- Pick your UUIDs once, at random, and never change them, or every phone that knew the board has to learn it again.
- Notify, do not make the phone poll. A notification costs one short packet only when something changed.
- Keep each value short. One notification carries 20 bytes unless the phone and board agree on more.
- Start advertising again when a phone leaves, or the board can never be found again until it restarts.
- Anyone in range can connect to a board like this one. It may switch an LED, but nothing that matters without Bluetooth pairing and a design for it.

### The deeper idea

The 20 bytes come from the smallest packet Bluetooth LE allows: 23 bytes of data, less 3 for the operation and the characteristic's number. A phone and the board can agree on a larger packet, the MTU, after connecting.

Advertising is how the radio saves power. A board that only advertises wakes its radio for a few milliseconds every so often, and sleeps in between. Wi-Fi keeps its radio listening far more. That is why battery sensors so often use Bluetooth LE: some just advertise their reading in the advert itself and never accept a connection. That kind is a **beacon**.

## Wire

- IO33 -> one leg of the button. The button's other leg -> GND.
- IO23 -> 68 Ohm resistor -> blue LED long leg.
- LED short leg -> GND.

The button uses the pin's own pull-up, so pressed reads LOW, as in the Uno's lesson 6. IO33 is a free pin that is not read at boot.

A blue LED drops about 2.9 V, so on 3.3 V only about 0.4 V is left for the resistor and the pin. With 68 Ohm the LED takes (3.3 V - 2.9 V) / (68 + 33 + 15 Ohm) = 3.4 mA in the simulator, where 33 Ohm is the pin and 15 Ohm the LED's own resistance.

### Scene: led-resistor (ohms: 68, color: blue, board: esp32)

Slide the resistor up to 220 Ohm, the one a red LED uses, and the blue LED gets only about 1.5 mA. A real blue LED drops a little less at so small a current, so it takes a few milliamps more than the drawing shows.

## Code

```cpp
BLEDevice::init(DEVICE_NAME);
BLEServer *server = BLEDevice::createServer();
BLEService *service = server->createService(SERVICE_UUID);
```

The radio gets its name, then a GATT server, then one service on it. `->` calls a function on an object the library made and handed back as a pointer, as `.` does on an object of your own.

```cpp
BLECharacteristic *led = service->createCharacteristic(
    LED_UUID,
    BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_WRITE);
led->setCallbacks(new LedEvents());
```

The properties are bits joined with `|`, so one characteristic can be read and written. `LedEvents` is a class with an `onWrite()` the library calls each time the phone writes.

```cpp
class LedEvents : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic *characteristic) {
    String value = characteristic->getValue();
```

`: public BLECharacteristicCallbacks` makes `LedEvents` a kind of callbacks object, with its own version of `onWrite()`. `getValue()` gives what the phone wrote.

```cpp
buttonCharacteristic->setValue(words);
buttonCharacteristic->notify();
```

Set the new value, then push it to the phone. `buttonChange()` debounces the button first, so one press sends one `down` and one `up`.

## Simulate

Run it. The serial monitor says `Advertising as Den Button`. Press the button and it prints `Button down`, then `Button up` when you let go, each one also set and notified on the button characteristic.

The simulator has a simulated phone that sees the board's advert, but the lesson's check cannot connect it, write the LED characteristic or read a notification. So the check here reads only the serial port: the advert, then `Button down` and `Button up` for one press. The phone's half, the LED switching on a write, is tried on the real board. The simulator runs your code, not the real chip, and its Bluetooth is simulated.

## Build

The BLE library comes with the ESP32 boards package. Flash the lesson and open the serial monitor at 115200 baud. On a phone, install any Bluetooth LE explorer app, the kind that lists services and characteristics.

1. Scan, and connect to Den Button. The serial monitor says `Phone connected`.
2. Open the service, find the characteristic ending `26a8` with notify, and switch notifications on.
3. Press the button: the phone shows `down`, then `up`.
4. Write `1` as text to the other characteristic: the LED lights. Write `0` and it goes out.

- If the phone never lists Den Button, it may need location or nearby devices turned on for Bluetooth scans.
- If it lists the board but will not connect a second time, check that the sketch starts advertising again in `onDisconnect`.

## Try it

Two changes to what the button sends: a count of presses, and nothing at all while no phone is connected.

## Done

You made the board a Bluetooth LE device: it advertises, serves one service with a writable LED characteristic and a notifying button characteristic, and pushes each change to the phone. You know why notifications beat polling, and why a blue LED needs a smaller resistor at 3.3 V. Next, two cores and tasks, so the board can do several things at once without one waiting for another.
