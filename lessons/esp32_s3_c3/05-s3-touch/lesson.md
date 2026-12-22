---
id: esp32_s3_c3-05
track: esp32_s3_c3
number: 5
title: The S3's touch pins read the other way
board: esp32s3
goal: Toggle an LED from a touch pad on the S3, with a threshold set from the pad's own reading at start-up, and say why the same test is the wrong way round on the ESP32.
parts:
  - {name: Touch pad (a wire end or copper tape), kind: touch_pad}
  - {name: Red LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
datasheet: ESP32-S3 Technical Reference Manual, the touch sensor part of the "On-Chip Sensors and Analog Signal Processing" chapter, and the datasheet's pin list for the touch channels.
check:
  kind: pin
  run_ms: 1900
  steps:
    - {at_ms: 500, set: pad, control: touched, value: true}
    - {at_ms: 800, set: pad, control: touched, value: false}
    - {at_ms: 1100, set: pad, control: touched, value: true}
    - {at_ms: 1400, set: pad, control: touched, value: false}
  expect:
    - {pin: GPIO17, at_ms: 400, level: low}
    - {pin: GPIO17, at_ms: 1000, level: high}
    - {pin: GPIO17, at_ms: 1700, level: low}
  prompt: >-
    Keep your fingers off the pad while the board starts. Then touch it and
    the LED comes on, and touch it again and the LED goes off.
quiz:
  - question: A finger touches a pad on an S3 touch pin. What does touchRead do?
    choices: [It rises, It falls, It stays the same]
    answer: 0
    why: The S3 times a fixed number of charges of the pad, and a finger makes them take longer, so the number rises. On the ESP32 it falls.
  - question: Why does the sketch measure the pad at start-up instead of using a fixed number?
    choices:
      - The reading with nothing touching depends on the pad, its wire and the board
      - touchRead only works after a delay
      - A fixed number does not compile on the S3
    answer: 0
    why: A longer wire or a bigger pad reads higher with nothing on it. A threshold made from the pad's own baseline fits whatever pad is wired.
  - question: Which of these S3 touch pins is a poor choice for a pad?
    choices: [GPIO 3, GPIO 4, GPIO 5]
    answer: 0
    why: GPIO 3 is touch channel T3 but also a strapping pin, read at power-on. 4 and 5 are free.
---

## Learn

The ESP32 track's touch lesson read a pad whose number fell when a finger came near. The S3 has touch pins too, on GPIO 1 to 14 as channels T1 to T14, and a newer touch sensor behind them. It reads the other way: **a finger makes the number rise.**

Both sensors measure the pad's **capacitance**, how much charge it holds. A finger near the pad adds to it, because the body holds charge too. The ESP32 counts how many times it can charge and empty the pad in a fixed time; a finger slows each one down, so the count falls. The S3 times how long a fixed number of charges take; a finger makes them take longer, so the number rises. The S3's numbers are also far bigger: in the simulator a pad reads about 26000 with nothing on it and about 76000 under a firm finger, where the ESP32 read about 70 and 12.

So a sketch that tests `touchRead(pin) < 40` works on the ESP32 and never fires on the S3. The test has to go the right way for the chip, and the number has to suit the pad. This lesson measures the pad's reading with nothing on it, its **baseline**, when the board starts, and counts a touch above half as much again: 26000 + 13000 = 39000 in the simulator.

### Scene: touch (touched: yes, threshold: 150)

The S3's pad reads 26000 with nothing on it and 76000 under a firm finger. Half as much again as the baseline is 39000, so the touch passes it. The same threshold the ESP32 way round, 67 %, would never be passed, because the S3's number goes up.

### Good practice

- Set the touch threshold from the pad's own baseline at start-up, never from a number copied from another board, pad or wire.
- Keep fingers off the pads while the board starts, or the baseline includes the finger.
- Write the touch test in one place, so moving the sketch between the ESP32 and the S3 changes one function, as exercise 2 does.
- Use touch channels that are not strapping pins: GPIO 3 is T3 but is read at power-on, so pick from 1, 2 and 4 to 14.
- Keep the wire from pin to pad short and away from other wires. A longer wire adds capacitance and noise of its own.

### The deeper idea

The touch sensor needs no part of its own: the pin charges the pad through a tiny current inside the chip and watches the voltage cross two levels. Copper tape, a coin or a bare wire end works as a pad, and so does a pad behind 2 or 3 mm of plastic, because a finger still adds capacitance through it. That is how a touch button can sit behind a sealed front panel.

The chip can also watch a pad by itself. `touchAttachInterrupt(pin, function, threshold)` runs the function when the reading passes the threshold, with no reading in `loop()`, and the same sensor can wake the chip from deep sleep.

## Wire

- GPIO 4 -> a short wire to the pad: a bare wire end, a coin, or a square of copper tape.
- GPIO 17 -> 220 Ohm resistor -> LED long leg (the anode).
- LED short leg (the cathode) -> GND.

### Scene: pinout

GPIO 4 and GPIO 17 are lit. GPIO 4 is touch channel T4. GPIO 17 is not a touch pin, a strapping pin or a flash pin, so it is free for the LED. GPIO 3 is marked as a boot pin, the one touch channel to pass over. The LED takes (3.3 V - 1.8 V) / (220 + 33 Ohm) = 5.9 mA, about 5.7 mA in the simulator.

## Code

```cpp
uint32_t baseline = measureBaseline();
threshold = baseline + baseline / 2;
```

`measureBaseline()` averages eight readings with nothing on the pad. The threshold is half as much again. `uint32_t` is an unsigned 32-bit number, because the S3's readings go far past the 32767 an Uno's `int` holds.

```cpp
bool touched = touchRead(TOUCH_PIN) > threshold;
```

The S3's test: more than the threshold is a touch.

```cpp
if (touched && !wasTouched) {
  ledOn = !ledOn;
```

As in the Uno's toggle lesson, the LED changes only on the way into a touch, so a finger held on the pad toggles it once.

## Simulate

Run it. The serial monitor shows `Baseline: 26000, threshold: 39000`. Turn on Touched on the pad and the LED comes on; turn it off and on again and the LED goes off. Lower the pad's Strength to 0.2 and touch it: the reading only reaches 36000, under the threshold, and nothing happens, like a fingertip that only brushes the pad.

The simulator runs your code, not the real chip, and a real pad reads different numbers. The check touches the pad twice and reads GPIO 17 before, between and after.

### Scene: timing (pins: GPIO17, from_ms: 0, to_ms: 1900)

This is the check's run. The pad is touched at 500 ms and 1100 ms and let go at 800 ms and 1400 ms. GPIO 17 goes high at the first touch and low at the second, and letting go changes nothing.

## Build

Wire it, pick ESP32S3 Dev Module, flash the lesson and open the serial monitor at 115200 baud with your hands off the pad.

- Note the baseline it prints, then touch the pad and add a line printing `touchRead(TOUCH_PIN)` to see how far your finger raises it. Half as much again suits most pads.
- If it fires on its own, the wire is long or runs beside another: shorten it, or raise the threshold.
- If it never fires, check the pad is on GPIO 4, and that you did not touch it while the board started.

## Try it

Three changes: a second pad, so it has a circuit of its own, one sketch for both chips, and a threshold that ignores a light touch.

## Done

You read an S3 touch pin, whose number rises under a finger where the ESP32's falls, and set the threshold from the pad's own baseline so it suits any pad. Next, choosing between the ESP32, the S3 and the C3 for a job, and moving a sketch from one to another.
