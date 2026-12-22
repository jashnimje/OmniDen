---
id: uno-15
track: uno
number: 15
title: A phone switches the LED over Bluetooth
plan: 15
board: uno
goal: Switch the LED on pin 9 from a phone over Bluetooth with an HC-05 on SoftwareSerial, with a divider that keeps the HC-05's 3.3 V input safe.
parts:
  - {name: HC-05 Bluetooth module, kind: hc05}
  - {name: 1 kOhm resistor, kind: resistor}
  - {name: 2 kOhm resistor, kind: resistor}
  - {name: LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: >-
  The HC-05's RXD pin is a 3.3 V input, and the Uno's pins give 5 V. Never
  wire pin 11 straight to RXD: always go through the 1 kOhm and 2 kOhm
  divider, which brings 5 V down to 3.33 V. Power the module from 5V only
  when it is on its usual breakout board, which has its own 3.3 V regulator
  and marks VCC as 3.6 to 6 V.
datasheet: HC-05 datasheet, the pin table (the 3.3 V levels on TXD and RXD) and the AT command list.
check:
  kind: serial
  steps:
    - {at_ms: 200, set: bt, control: connected, value: true}
    - {at_ms: 500, set: bt, control: send, value: "on\n"}
    - {at_ms: 1500, set: bt, control: send, value: "off\n"}
  lines: ["Bluetooth LED ready.", "LED on", "LED off"]
  prompt: >-
    Pair the phone with the HC-05 (the PIN is 1234 on most modules), connect
    to it from the Omni Den app's Bluetooth terminal, and send on, then off.
    The LED follows, and the serial monitor at 9600 baud shows each answer.
quiz:
  - question: The divider has 1 kOhm from pin 11 to RXD and 2 kOhm from RXD to GND. What does RXD see when pin 11 is HIGH?
    choices: [5 V, 3.33 V, 1.67 V]
    answer: 1
    why: The bottom resistor takes its share of the 5 V, 5 x 2000 / (1000 + 2000) = 3.33 V, close to the 3.3 V that RXD works at.
  - question: Why does the HC-05 use SoftwareSerial on pins 10 and 11 instead of pins 0 and 1?
    choices:
      - Pins 0 and 1 carry the USB serial link, which uploads and the serial monitor need
      - SoftwareSerial is faster than the built-in serial port
      - The HC-05 only works on pins 10 and 11
    answer: 0
    why: A module on pins 0 and 1 talks over the top of the USB link, and uploads fail while it is wired there.
  - question: Why can the HC-05's TXD go straight to pin 10, with no divider?
    choices:
      - Its 3.3 V HIGH is above the 3.0 V the Uno needs, and an output into an input harms neither
      - Pin 10 is a 3.3 V pin
      - It cannot, it needs a divider too
    answer: 0
    why: The divider protects a 3.3 V input from 5 V. Going the other way, 3.3 V into a 5 V input is safe and reads HIGH.
---

## Learn

The **HC-05** is a Bluetooth module that acts as a serial cable without the cable. Whatever a paired phone sends arrives on its **TXD** pin as serial bytes, and whatever the board sends into its **RXD** pin goes out to the phone. On the board's side it is the same `print` and `read` you used with the serial monitor in lesson 05.

The Uno has one built-in serial port, on pins 0 and 1, and USB already uses it for uploads and the serial monitor. **SoftwareSerial** makes a second serial port on any two pins in code: it times each bit itself, which is fine at 9600 baud. Here pin 10 listens to the HC-05 and pin 11 talks to it.

### Scene: serial (byte: o, baud: 9600)

The letter o, the first byte of `on`, as it arrives on pin 10. At 9600 baud each bit lasts 1 / 9600 s = 104 us. A whole frame is a start bit, eight data bits lowest first and a stop bit, so it takes 10 x 104 us = 1.04 ms. SoftwareSerial has to sample every one of those bits at the right moment in code.

The HC-05 runs at 3.3 V inside. Its TXD gives 3.3 V for HIGH, and the Uno reads anything above 0.6 x 5 V = 3.0 V as HIGH, so TXD goes straight to pin 10. The other way needs care: pin 11 gives 5 V, and RXD is a 3.3 V input that 5 V can damage. A **voltage divider**, two resistors in series from the pin to GND, gives RXD the voltage at their middle: 5 V x 2 kOhm / (1 kOhm + 2 kOhm) = 3.33 V. It draws 5 V / 3 kOhm = 1.7 mA while pin 11 is HIGH, and nothing while it is LOW.

### Scene: level-shift (mode: divider, r1: 1k, r2: 2k)

The divider with the lesson's 1 kOhm from pin 11 and 2 kOhm to GND. Switch to direct to see RXD get the full 5 V, the wiring the safety note forbids.

### Good practice

- A 5 V output into a 3.3 V input always goes through a level shift, here the divider on RXD.
- A 3.3 V output into a 5 V input usually needs nothing, as long as 3.3 V is above the 5 V chip's HIGH threshold of 3 V.

### The deeper idea

The HC-05 has two modes. In **data mode**, the normal one, it passes bytes to and from the phone at 9600 baud. In **AT mode** it talks to the board instead, at 38400 baud, and takes commands that start with `AT`: `AT` answers `OK`, `AT+NAME=OmniDenLED` renames it, and `AT+UART?` shows its data speed. To get into AT mode, hold the small button on the module while you power it up, and let go once its LED blinks slowly, about once every 2 seconds. In data mode the LED blinks fast while it waits for a phone and gives two short blinks every couple of seconds once one is connected.

The HC-05 uses classic Bluetooth, not Bluetooth Low Energy. Some phones do not let apps use classic Bluetooth serial at all: if the phone pairs but the terminal never connects, that is the reason, and the serial monitor still works for testing.

## Wire

- HC-05 VCC -> 5V. HC-05 GND -> GND.
- HC-05 TXD -> pin 10.
- Pin 11 -> 1 kOhm resistor -> HC-05 RXD.
- HC-05 RXD -> 2 kOhm resistor -> GND. RXD sits at the middle of the two resistors.
- Pin 9 -> 220 Ohm resistor -> LED long leg (the anode). LED short leg -> GND.

If you have no 2 kOhm resistor, two 1 kOhm in series make one. The divider's middle should read about 3.3 V on the meter with the sketch running, since pin 11 rests HIGH between bytes. With 5 % resistors it lands between 3.22 V and 3.44 V, all close enough to 3.3 V for the HC-05's input.

The LED takes (5 V - 2 V) / 220 Ohm = 13.6 mA, inside the pin's 20 mA rating, and pin 9 can do PWM for the first exercise.

## Code

```cpp
#include <SoftwareSerial.h>
SoftwareSerial bluetooth(BT_RX_PIN, BT_TX_PIN);
```

The first pin is the one it listens on, the second the one it talks on. `bluetooth.begin(BT_BAUD)` in `setup()`, with `BT_BAUD` at 9600, sets the speed the HC-05 uses in data mode.

```cpp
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
```

`Stream` is what `Serial` and `bluetooth` have in common, so one function reads a line from either. A `String` is text that grows as characters are added, an easier cousin of lesson 05's char array. The `&` hands the function the caller's own link and line rather than a copy, so the characters it adds stay in `bluetoothLine` or `usbLine` between passes. It never waits: it takes what has arrived and says whether the line is complete, so `loop()` can check both links in turn.

```cpp
command.trim();
if (command == "on") {
```

`trim()` takes off spaces and the `\r` that many terminals send before the `\n`, so `on` matches however the line ended.

## Simulate

The HC-05 sits on the bench with a simulated phone behind it. Run the simulation, turn on Connected on the module, and send `on` from its phone box: the module passes the bytes out of its TXD pin at 9600 baud, SoftwareSerial on pin 10 reads them, and the LED lights. The module's received text shows `LED on`, the answer that came back over pin 11 and the divider. The sketch takes commands from the USB serial monitor too, so typing `on` and `off` there works as well. Put the meter's probes on the divider's middle and GND: it reads 3.31 V, a little under 3.33 V because the pin's own 25 Ohm sits on top of the 1 kOhm. Wire pin 11 straight to RXD instead and the simulator flags the 5 V on the module's 3.3 V input.

### Scene: timing (pins: D10 D9, from_ms: 498, to_ms: 508)

10 ms of the check's run, as the phone sends `on` at 500 ms. `on` with its newline is three bytes, three frames on pin 10 of 1.04 ms each. Once the newline is in, `loop()` runs the command and pin 9 goes high.

The check connects the phone, sends `on` and then `off`, and reads the serial port for `Bluetooth LED ready.`, `LED on` and `LED off`. On the real board you send them from the phone.

## Build

Wire the divider first and check its middle with the meter before the HC-05 goes in: about 3.3 V with the sketch running. Then fit the module, flash the lesson, and open the serial monitor at 9600 baud. The HC-05's LED blinks fast.

On the phone, pair with the module, called HC-05 unless someone renamed it. The PIN is 1234 on most modules, or 0000. Open the Omni Den app's Bluetooth terminal, connect to the module, and send `on`. The LED lights and the terminal answers `LED on`. If nothing comes back, check the two data wires: TXD goes to pin 10, the pin that listens, and RXD goes to the divider's middle. If the sketch prints `Bluetooth LED ready.` but the phone gets garbage, the module's data speed was changed: check it with `AT+UART?` in exercise 2.

## Try it

Two changes on the same wiring: a brightness command, and a bridge for talking to the module in AT mode.

## Done

You made a second serial port with SoftwareSerial, kept a 3.3 V input safe with a voltage divider, and switched the LED from a phone, with the serial monitor as a backup way in. Next, a motion alarm brings the PIR, the buzzer and the LCD together in one state machine.
