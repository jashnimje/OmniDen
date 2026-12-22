---
id: esp32_s3_c3-04
track: esp32_s3_c3
number: 4
title: The C3's RISC-V core and its pins
board: esp32c3
goal: Run a blink task and read a knob on the ESP32-C3, on pins that are free on its smaller set, and say what its one RISC-V core and its pin limits change for a sketch.
parts:
  - {name: Red LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
  - {name: 10 kOhm knob, kind: knob}
  - {name: 3.3 kOhm resistor, kind: resistor}
safety: >-
  The C3's pins work at 3.3 V and take 3.6 V at most, as on every chip in
  the family. Bring any 5 V signal down with a divider or a level shifter
  first. Never wire anything to GPIO 12 to 17, which belong to the flash
  chip.
datasheet: ESP32-C3 datasheet, the pin list in "Pin Definitions", the strapping pins table, and the ADC characteristics table for the input range at each attenuation.
check:
  kind: plot
  run_ms: 1800
  value: mV
  min: 1550
  max: 1750
  samples: 3
  prompt: >-
    Turn the knob to the middle and open the serial monitor at 115200 baud.
    It prints the chip, the core the blink task runs on, and about mV: 1650
    twice a second, while the LED on IO10 blinks.
quiz:
  - question: How many cores does the ESP32-C3 have?
    choices: [One, Two, Four]
    answer: 0
    why: The C3 has one RISC-V core at 160 MHz. Tasks still work, taking turns on it, and xPortGetCoreID() always says 0.
  - question: A knob from 0 to 3.3 V goes into a C3 pin at the widest attenuation. What happens in the top part of its turn?
    choices:
      - It reads up to 3300 mV
      - It reads flat at about 2500 mV
      - The pin is damaged
    answer: 1
    why: The C3's ADC reads only up to about 2.5 V at its widest range, so from 2.5 V to 3.3 V the reading stays at the top. 3.3 V is still safe for the pin.
  - question: Which C3 pin is the BOOT button, read at power-on to choose how the chip starts?
    choices: [GPIO 9, GPIO 0, GPIO 10]
    answer: 0
    why: On the C3 the strapping pins are 2, 8 and 9, and the BOOT button is on 9. GPIO 0 is the BOOT pin on the ESP32 and the S3.
---

## Learn

The ESP32-C3 is the smallest and cheapest chip of the family. It keeps the Wi-Fi and Bluetooth LE, and changes the inside: one processor core in place of two, running at 160 MHz, with 400 KB of RAM. The core is **RISC-V**, an open design for the instructions a processor understands. Anyone may build a RISC-V chip without paying for the design, which is part of why the C3 costs less. The ESP32 and the S3 use Xtensa cores instead. For a sketch the difference does not show: the same board package compiles the same code for either kind of core.

One core still runs **tasks**. Lesson 10 of the ESP32 track put two tasks on two cores; on the C3 every task shares the one, and each `vTaskDelay` hands the core to the others while it waits. Here the blink is a task, and `loop()` reads the knob at the same time.

### Scene: cores (cores: 1, tasks: blink knob)

The one core takes turns: the blink task runs until its `vTaskDelay`, then `loop()` reads the knob, then the core is idle until one of them is due again.

The C3 has GPIO 0 to 21, fewer than the ESP32's 34, and each has a job to know about:

- **Flash pins, GPIO 12 to 17.** They run the flash chip, as 6 to 11 do on the ESP32. The DevKitM-1 does not bring them out.
- **Strapping pins, GPIO 2, 8 and 9.** GPIO 9 is the BOOT button: held low at power-on, the chip waits for a new program. GPIO 2 and 8 must not be held low then either. GPIO 8 also has the board's RGB LED on it.
- **USB, GPIO 18 and 19.** The chip's own USB port, as in lesson 1.
- **Serial, GPIO 20 and 21.** RX and TX of the serial port the board's USB chip uses.
- **Analog, GPIO 0 to 5.** Only six pins read voltages, on 12 bits, 0 to 4095. At the widest range the ADC reads only up to about **2.5 V**, not 3.1 V as on the ESP32, so a voltage from 2.5 V to 3.3 V reads at the top.
- **No DAC and no touch.** `dacWrite` and `touchRead` do not exist for the C3, and a sketch that calls them does not compile.

That leaves GPIO 0, 1, 3, 4, 5, 6, 7 and 10 free for anything, which is enough for most single-job boards. This lesson uses IO10 for the LED and IO3 for the knob.

### Scene: pinout

IO10 and IO3 are lit, with 3V3 and GND for the knob. The boot pins 2, 8 and 9, USB on 18 and 19 and the serial pins 20 and 21 are marked. The flash pins 12 to 17 are not on the header at all.

### Good practice

- Every pin works at 3.3 V. Put a divider or a level shifter between any 5 V signal and the C3.
- Leave GPIO 2, 8 and 9 free of anything that holds them low when the board starts, and never wire GPIO 12 to 17.
- Keep an analog signal inside 0 to 2.5 V on the C3. A divider on a 3.3 V part, such as the 3.3 kOhm in exercise 1, keeps the whole range readable.
- Give every pin a named constant. A sketch moved from the ESP32 to the C3 then changes in one line per pin: the C3 has no GPIO 23, for one.

### The deeper idea

The ADC turns a voltage into a number by comparing it with a reference inside the chip, and attenuation divides the input down before it is compared. The C3's reference is about 0.75 V, and its four attenuations stretch that to about 0.75, 1.05, 1.3 and 2.5 V at the top. Between 0 and its top the reading rises in a straight line: at 11 dB, 1.65 V reads 4096 x 1.65 / 2.5 = 2703, and `analogReadMilliVolts` turns that back into 1650.

One core also means a task that never waits starves the others. `loop()` here waits in `delay()`, and the blink task in `vTaskDelay()`, so both get their turn. A task that spins without waiting is what the task watchdog looks for, as the ESP32 track showed.

## Wire

- IO10 -> 220 Ohm resistor -> LED long leg (the anode).
- LED short leg (the cathode) -> GND.
- Knob, one end -> 3V3, the other end -> GND, the middle leg (the wiper) -> IO3.

IO10 and IO3 are not strapping, flash, USB or serial pins, and IO3 is one of the six that read voltages. The LED takes (3.3 V - 1.8 V) / (220 + 33 Ohm) = 5.9 mA, about 5.7 mA in the simulator, well inside the pin's 20 mA. The knob takes 3.3 V / 10 kOhm = 0.33 mA from 3V3.

## Code

```cpp
xTaskCreate(blinkTask, "blink", 2048, NULL, 1, NULL);
```

Starts the blink as a task: the function, a name, 2048 bytes of stack, nothing passed in, priority 1, and no handle kept. On the C3 there is no core to pin it to, so this is `xTaskCreate`, not `xTaskCreatePinnedToCore`.

```cpp
Serial.printf("Blink task on core %d\n", xPortGetCoreID());
```

`xPortGetCoreID()` says which core runs the code. On the C3 it is always 0.

```cpp
analogSetPinAttenuation(KNOB_PIN, ADC_11db);
Serial.printf("mV: %d\n", analogReadMilliVolts(KNOB_PIN));
```

The widest range, 0 to about 2.5 V, then the reading in millivolts, which the plotter graphs as `mV`.

### Scene: adc (volts: 1.65, atten: 11db)

The knob in the middle puts 1.65 V on IO3, which reads 2703 of 4095. Slide the voltage past 2.5 V and the reading sticks at the top. Try the narrower attenuations to see how little each one reads.

## Simulate

Run it. The serial monitor shows `Chip: ESP32-C3, 1 core, 160 MHz`, then `Blink task on core 0`, then about `mV: 1650` twice a second while the LED blinks.

### Scene: timing (pins: IO10, from_ms: 0, to_ms: 1800)

The blink task holds IO10 high for 250 ms and low for 250 ms, while `loop()` prints a reading every 500 ms on the same core.

Turn the knob all the way up and the reading stops at 2500 mV, though the wiper is at 3.3 V. Then change `KNOB_PIN` to 9 and run it again: the simulator warns that IO9 is a boot pin, and a knob turned down there would hold it low at start-up.

The simulator runs your code, not the real chip, and its timing is approximate. The check plots `mV` with the knob in the middle and wants three readings from 1550 to 1750.

## Build

Pick ESP32C3 Dev Module as the board, plug in the DevKitM-1, wire the LED and the knob, flash the lesson and open the serial monitor at 115200 baud.

- If the serial monitor stays empty on a board with only a USB-C socket wired to the chip itself, turn on USB CDC On Boot in the board settings, as in lesson 1.
- If the reading never changes, check the wiper is on IO3 and the knob's ends are on 3V3 and GND.
- If the board will not start after wiring, check nothing holds IO2, IO8 or IO9 low.

## Try it

Three changes. The first adds a resistor to the knob, so it has a circuit of its own, and the second uses the BOOT button on IO9.

## Done

You ran a task beside `loop()` on the C3's single RISC-V core, read a knob inside the C3's 2.5 V analog range, and kept clear of its strapping, flash, USB and serial pins. Next, the S3's touch pins, which read the other way round from the ESP32's.
