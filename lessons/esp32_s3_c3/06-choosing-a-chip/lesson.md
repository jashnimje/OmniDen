---
id: esp32_s3_c3-06
track: esp32_s3_c3
number: 6
title: Choosing between the ESP32, the S3 and the C3
board: esp32c3
goal: Pick the ESP32, the S3 or the C3 for a job from what the job needs, and move a sketch from one to another by changing its pin constants and the lines only one chip has.
parts:
  - {name: Red LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
  - {name: HC-SR04 distance sensor, kind: hcsr04}
  - {name: 1 kOhm resistor, kind: resistor}
  - {name: 2 kOhm resistor, kind: resistor}
  - {name: Push button, kind: button}
safety: >-
  All three chips take 3.6 V at most on a pin. A divider or level shifter
  that a sketch needed on the ESP32 comes along when it moves to the S3 or
  the C3, such as the HC-SR04's 5 V echo in exercise 1.
datasheet: The ESP32, ESP32-S3 and ESP32-C3 datasheets, the feature list at the start of each one and each one's pin list.
check:
  kind: serial
  run_ms: 1500
  lines:
    - "Chip: ESP32-C3, 1 core, 160 MHz"
    - "Analog pins: 6"
    - "Touch: no"
    - "DAC: no"
    - "Bluetooth: LE only"
    - "PSRAM: none"
    - Blinking on GPIO 10
  prompt: >-
    Open the serial monitor at 115200 baud. The C3 says what it has and what
    it lacks, and the LED on IO10 blinks.
quiz:
  - question: A sketch talks to a phone's Bluetooth serial terminal the way the HC-05 lesson did. Which chip can do that on its own?
    choices: [The ESP32, The S3, The C3]
    answer: 0
    why: Bluetooth serial uses Classic Bluetooth, which only the ESP32 has. The S3 and the C3 have Bluetooth LE only.
  - question: A display that needs a 150 KB frame buffer, and a USB keyboard the board pretends to be. Which chip suits it?
    choices: [The S3 with PSRAM, The C3, Any of the three]
    answer: 0
    why: The S3 has its own USB, so it can act as a keyboard, and PSRAM holds a big buffer. The C3 has no PSRAM and the ESP32 talks USB only through a serial chip.
  - question: A sketch that used GPIO 23 moves to the C3. What has to change?
    choices:
      - Nothing, the pin number is the same
      - The pin constant, because the C3 has only GPIO 0 to 21
      - The whole sketch, because the C3 is RISC-V
    answer: 1
    why: The same code compiles for the RISC-V core. Only the pin has to move, to a free C3 pin such as 10, and a named constant makes that one line.
---

## Learn

The three chips in this track and the last one share most things: Wi-Fi on 2.4 GHz, Bluetooth LE, 3.3 V pins, the same board package and most of the same libraries. A sketch that blinks, reads a button, joins Wi-Fi or talks MQTT runs on any of them. What differs is the rest, and the job decides which of those matters.

| | ESP32 | ESP32-S3 | ESP32-C3 |
| --- | --- | --- | --- |
| Cores | 2, Xtensa, 240 MHz | 2, Xtensa, 240 MHz | 1, RISC-V, 160 MHz |
| RAM | 520 KB | 512 KB | 400 KB |
| PSRAM | on some modules | on many modules, 8 MB on the N16R8 | none |
| USB | through a USB-to-serial chip | its own, on GPIO 19 and 20 | its own serial port, on GPIO 18 and 19 |
| GPIO | 34 | 45 | 22 |
| Analog pins | 18, 10 of them lost while Wi-Fi is on | 20 | 6 |
| DAC | 2, on GPIO 25 and 26 | none | none |
| Touch pins | 10, the reading falls | 14, the reading rises | none |
| Bluetooth | Classic and LE | LE only | LE only |
| Board size and cost | middle | largest and costliest | smallest and cheapest |

Read the table from the job:

- **A small sensor or switch on Wi-Fi,** with a few pins and a low price, often on a battery: the **C3**.
- **A screen, a camera, sound, or a board the computer sees as a keyboard,** where memory and USB matter: the **S3** with PSRAM.
- **A DAC, Classic Bluetooth** (a phone's Bluetooth serial terminal, or audio to a speaker), or the most guides and examples: the **ESP32**.

Moving a sketch, a **port**, is mostly pins. The C3 has no GPIO 23, so this lesson's sketch is the ESP32 track's first blink with its LED moved to GPIO 10. A part the new chip lacks needs another way: no touch on the C3 means a push button, and no DAC means PWM through a resistor and capacitor.

### Good practice

- Choose from the job: list the pins, memory, radio, USB and power it needs, then take the smallest chip that has them.
- Keep every pin a named constant at the top, so a port changes one line per pin.
- Check each moved pin against the new chip's own lists: its strapping pins, flash pins, USB pins and analog pins all sit on different numbers.
- Keep one sketch for several chips with `#if defined(CONFIG_IDF_TARGET_ESP32C3)` around the lines that differ, rather than two copies that drift apart.
- Every chip in the family works at 3.3 V: a divider or level shifter on the old board moves with the sketch.

### The deeper idea

The board package defines a name for the chip it compiles for: `CONFIG_IDF_TARGET_ESP32C3`, `CONFIG_IDF_TARGET_ESP32S3`, or `CONFIG_IDF_TARGET_ESP32` for the first ESP32. `#if` checks it before the compiler sees the code, so the lines for the other chips are left out entirely. A call such as `touchRead` that only exists on some chips can live inside an `#if` and the sketch still compiles for the C3, where a plain call would not.

The RISC-V core changes nothing in the sketch itself. The compiler turns the same C++ into RISC-V instructions for the C3 and Xtensa instructions for the others, which is why the board package, not the sketch, decides the core.

## Wire

- IO10 -> 220 Ohm resistor -> LED long leg (the anode).
- LED short leg (the cathode) -> GND.

### Scene: pinout (board: esp32, pins: IO23)

On the ESP32 this LED was on IO23, lit here on the ESP32's header.

### Scene: pinout

On the C3 there is no GPIO 23, and the LED moves to IO10. GPIO 10 is free on the C3: not strapping (2, 8 and 9), not flash (12 to 17), not USB (18 and 19) and not serial (20 and 21). Compare the marks on the two headers: the boot and serial pins sit on different numbers on each chip. The LED takes (3.3 V - 1.8 V) / (220 + 33 Ohm) = 5.9 mA, about 5.7 mA in the simulator, as it did on the ESP32.

## Code

```cpp
#if defined(CONFIG_IDF_TARGET_ESP32C3)
const int LED_PIN = 10;
const char *TOUCH = "no";
```

One block of constants for each chip. The compiler keeps only the block for the chip it compiles for, and the rest of the sketch is the same on all three.

```cpp
Serial.printf("Chip: %s, %d %s, %lu MHz\n", ESP.getChipModel(), cores,
              cores == 1 ? "core" : "cores",
              (unsigned long)ESP.getCpuFreqMHz());
```

The chip answers for itself what it is, how many cores it has and how fast they run.

```cpp
uint32_t psram = ESP.getPsramSize();
```

0 on the C3, which has none, and on an S3 or ESP32 module without it.

## Simulate

Run it. The serial monitor lists what the C3 has: one core at 160 MHz, six analog pins, no touch, no DAC, Bluetooth LE only and no PSRAM, then the LED on IO10 blinks. Try `dacWrite(25, 128);` in `setup()` and run it again: the simulator refuses the sketch, because the C3 has no `dacWrite`, as the real compiler does.

The simulator runs your code, not the real chip. The check reads the serial port for every line of the list, in order.

## Build

Pick ESP32C3 Dev Module, wire the LED to IO10, flash the lesson and open the serial monitor at 115200 baud. If you have an ESP32 or an S3 too, pick its board and flash the same sketch without changing a line: it lists that chip and blinks on its own pin, 23 on the ESP32 and 17 on the S3.

## Try it

Two ports from earlier lessons, each with a circuit of its own: a sensor whose pins move, and a touch pad that has to become a button.

## Done

You compared the ESP32, the S3 and the C3, picked one from what a job needs, and moved a sketch to the C3 by changing its pin constants and replacing what the C3 lacks. That finishes the S3 and C3 track: the rest of the courses run on whichever of the family you have.
