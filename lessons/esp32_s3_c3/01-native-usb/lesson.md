---
id: esp32_s3_c3-01
track: esp32_s3_c3
number: 1
title: The S3's own USB and its serial port
plan: 32
board: esp32s3
goal: Use the ESP32-S3's own USB port for uploads and the serial monitor, wait for the port without hanging, and say which S3 pins are taken by USB, by the start-up and by the flash and PSRAM.
parts:
  - {name: Red LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: >-
  The S3 works at 3.3 V on every pin and takes 3.6 V at most, as the ESP32
  does. Never wire anything to GPIO 19 and 20, which are the USB data
  lines, or to GPIO 35 to 37 on a board with 8 MB of PSRAM, which run the
  PSRAM.
datasheet: ESP32-S3 datasheet, "Strapping Pins" and the USB Serial/JTAG controller; the ESP32-S3-WROOM-1 datasheet, the pin table and its note on modules with octal PSRAM.
check:
  kind: serial
  run_ms: 2500
  lines:
    - "/Chip: ESP32-S3, 2 cores, 240 MHz/"
    - "/Serial: the (S3's own USB, on GPIO 19 and 20|USB-to-serial chip, on GPIO 43 and 44)/"
    - "Seconds: 1"
    - "Seconds: 2"
  prompt: >-
    Plug the cable into the socket marked USB and open the serial monitor.
    It shows the chip, which port Serial is, and the seconds counting, and
    the LED on GPIO 4 blinks with them.
quiz:
  - question: Why does the sketch wait for Serial, and why only for 3 seconds?
    choices:
      - The native port opens only once the computer has found the board, and a board with no computer must still start
      - The chip needs 3 seconds to warm up
      - Serial.begin() takes 3 seconds on the S3
    answer: 0
    why: After a reset the USB port disappears and comes back, so the first lines can be printed before the monitor is listening. With no computer at all the port never opens, so the wait must end.
  - question: You wire a button to GPIO 20 and the board stops showing up on the computer. Why?
    choices:
      - GPIO 20 is input only
      - GPIO 19 and 20 are the USB data lines, D- and D+
      - GPIO 20 is a strapping pin
    answer: 1
    why: The S3's own USB uses GPIO 19 and 20. Anything else on them breaks the USB signal.
  - question: Which pins does the S3 read at start-up to decide how to boot?
    choices: ["0, 3, 45 and 46", "0, 2, 5, 12 and 15", "19 and 20"]
    answer: 0
    why: GPIO 0, 3, 45 and 46 are the S3's strapping pins. 0, 2, 5, 12 and 15 are the ESP32's, and 19 and 20 are USB.
---

## Learn

The ESP32-S3 is the newer, bigger sister of the ESP32: two cores at 240 MHz again, 512 KB of RAM, Wi-Fi and Bluetooth LE, and one thing the ESP32 lacks, **USB built into the chip**. The ESP32 needs a separate USB-to-serial chip on its board to talk to the computer. The S3 can be the USB device itself, on GPIO 19 (D-) and GPIO 20 (D+).

The DevKitC-1 has two USB sockets to show both ways. The one marked **UART** goes through a USB-to-serial chip to the S3's first serial port on GPIO 43 and 44, as on the ESP32 board. The one marked **USB** goes straight to GPIO 19 and 20. Either one uploads a program and runs the serial monitor.

On the native port, the chip shows up on the computer as a serial port of its own, a **USB CDC** device. The board setting **USB CDC On Boot** decides what `Serial` means in the sketch: turned on, `Serial` is the native USB port, and turned off, it is the serial port on GPIO 43 and 44. The sketch prints which one it got.

The native port behaves differently in two ways. The 115200 in `Serial.begin(115200)` is ignored on it: USB carries the data as fast as it goes. And every reset unplugs the board from the computer's point of view for a moment, so the port vanishes and comes back. Lines printed in the first moments after a reset go nowhere unless the sketch waits for the computer to open the port. `Serial` reads true once it is open, so the sketch waits for that, for 3 seconds at most.

The pins to leave alone are not the ESP32's:

- **USB, GPIO 19 and 20.**
- **Strapping pins, GPIO 0, 3, 45 and 46.** GPIO 0 is the BOOT button again. GPIO 45 picks the flash voltage and GPIO 46 works with GPIO 0 on the boot mode, so keep anything that holds a level off them.
- **Flash and PSRAM.** The flash uses pins the module keeps inside. On a module with 8 MB of octal PSRAM, such as the N16R8, GPIO 35, 36 and 37 also run the PSRAM.
- **The serial pins, GPIO 43 and 44.**

### Scene: pinout (pins: GPIO4)

GPIO 4, this lesson's LED pin, is lit. Every pin in the list above carries a mark on the header: the boot pins 0, 3, 45 and 46, the PSRAM pins 35 to 37, USB on 19 and 20, and the serial pins 43 and 44.

### Good practice

- Wait for the native port with a time limit, never with `while (!Serial)` alone: a board on a charger has no computer and would wait for ever.
- Keep GPIO 19 and 20 for USB, and GPIO 35 to 37 free on a board with octal PSRAM.
- Leave the strapping pins 0, 3, 45 and 46 free while there are others.
- Every pin is still 3.3 V: a 5 V signal needs a divider or a level shifter, and a 3.3 V part such as the HC-05's RXD needs nothing.
- When the native port will not upload, hold BOOT, press and let go of RST, then let go of BOOT, and the chip waits in its own download mode.

### The deeper idea

The S3's chip has two USB parts. The **USB Serial/JTAG** part is fixed: it is always a serial port plus a debug port, and the chip can upload through it even when the sketch is broken. The **USB OTG** part can be made into other devices, such as a keyboard or a disk, by a library. Uploads and the serial monitor use the first one, which is why the native port works on a brand new board.

The S3's serial ports are not tied to pins. Its pin matrix can join a UART to almost any GPIO, so `Serial1` can sit on GPIO 17 and 18, or on others, picked in `Serial1.begin()`.

## Wire

- GPIO 4 -> 220 Ohm resistor -> LED long leg.
- LED short leg -> GND.

GPIO 4 is not USB, not a strapping pin and not the flash, so it is safe for an output. The S3's pins are 3.3 V with about 33 Ohm inside, so the LED takes (3.3 V - 1.8 V) / (220 + 33 Ohm) = 5.9 mA, as on the ESP32.

## Code

```cpp
unsigned long started = millis();
while (!Serial && millis() - started < WAIT_FOR_PORT_MS) {
  delay(10);
}
```

`!Serial` is true while the computer has not opened the port. The loop ends as soon as it opens, or after 3 seconds, whichever comes first.

```cpp
#if ARDUINO_USB_CDC_ON_BOOT
  Serial.println("Serial: the S3's own USB, on GPIO 19 and 20");
#else
  Serial.println("Serial: the USB-to-serial chip, on GPIO 43 and 44");
#endif
```

`#if` is read by the compiler, not by the board: it keeps one of the two lines and drops the other, depending on the USB CDC On Boot setting.

```cpp
if (millis() - tickedMs >= TICK_MS) {
  tickedMs = millis();
  seconds++;
```

The count uses `millis()`, as lesson 8 of the Uno track did, so the loop stays free for the exercises.

## Simulate

Run it. The serial monitor shows `Chip: ESP32-S3, 2 cores, 240 MHz`, then the seconds, and the LED on GPIO 4 blinks with them.

### Scene: timing (pins: GPIO4, from_ms: 0, to_ms: 2500)

GPIO 4 goes high at `Seconds: 1` and low at `Seconds: 2`, a second each, set by the `millis()` count in `loop()`.

The simulator has no USB CDC On Boot setting, so it prints the line for GPIO 43 and 44. Move the wire from GPIO 4 to GPIO 19, change `LED_PIN` to 19 and run it again: the simulator warns that GPIO 19 is one of the chip's own USB lines.

The simulator runs your code, not the real chip, and its timing is approximate. The check reads the serial port for the chip line, either Serial line, and `Seconds: 1` and `Seconds: 2`.

## Build

In the board manager's ESP32 boards package, pick ESP32S3 Dev Module, set USB CDC On Boot to Enabled, and on an N16R8 set the flash size to 16 MB and PSRAM to OPI PSRAM. Plug the cable into the socket marked USB, wire the LED, flash the lesson and open the serial monitor.

- If the port vanishes during the upload and the upload fails, that is the board resetting itself: upload again, or hold BOOT and press RST to stay in download mode.
- If the monitor shows nothing, check USB CDC On Boot is on, or move the cable to the UART socket.
- If the first lines are missing, make the wait longer.

## Try it

Two changes. The first uses the native port both ways, and the second puts a second serial port on pins of your choice.

## Done

You used the S3's own USB as the serial port, waited for it without hanging, and learned which S3 pins are taken: USB on 19 and 20, the strapping pins 0, 3, 45 and 46, and 35 to 37 on an octal PSRAM board. Next, that PSRAM: the extra 8 MB of memory and when it matters.
