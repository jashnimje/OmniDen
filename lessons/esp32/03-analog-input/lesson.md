---
id: esp32-03
track: esp32
number: 3
title: Analog input, with a range you set
plan: 23
board: esp32
goal: Read a knob with the ESP32's 12-bit ADC, set the attenuation for the range you need, turn the reading into millivolts, and keep analog inputs on pins that still read once Wi-Fi is on.
parts:
  - {name: 10 kOhm knob, kind: knob}
safety: >-
  The analog pins take 3.3 V at most, like every ESP32 pin, and read only
  up to about 3.1 V. Bring anything higher, such as the 5V pin or a
  battery, down with a divider first, and work the divider out at the
  highest voltage it will ever see.
datasheet: ESP32 datasheet, "Analog-to-Digital Converter (ADC)", the table of attenuations and their ranges, and the note on ADC2 and Wi-Fi.
check:
  kind: plot
  run_ms: 1200
  value: mV
  min: 1600
  max: 1700
  samples: 5
  prompt: >-
    Turn the knob to the middle and open the serial monitor at 115200 baud.
    mV reads about 1650, and turning the knob moves it from near 0 to about
    3100.
quiz:
  - question: Wi-Fi is on. Which pin can still read a knob?
    choices: [IO4, IO32, IO25]
    answer: 1
    why: IO32 is on ADC1, which works with Wi-Fi. IO4 and IO25 are on ADC2, which the Wi-Fi radio takes over while it runs.
  - question: Why use analogReadMilliVolts rather than raw x 3.3 / 4095?
    choices:
      - It reads faster
      - It uses the chip's own calibration and the attenuation's real range, and the raw count does not run 0 to 3.3 V
      - It reads 5 V
    answer: 1
    why: At 11 dB the raw count runs from about 0.15 V to 3.1 V, not 0 to 3.3 V, and each chip is a little different. analogReadMilliVolts allows for both.
  - question: A 12 V battery goes through 10 kOhm and then 3.3 kOhm to GND. What does the pin see between them?
    choices: [About 3.0 V, About 3.6 V, About 9 V]
    answer: 0
    why: 12 x 3.3 / (10 + 3.3) = 2.98 V, inside the 3.1 V range at 11 dB. The pin's reading times 13.3 / 3.3 gives the battery back.
---

## Learn

The Uno's `analogRead` gives 10 bits, 0 to 1023, for 0 to 5 V. The ESP32's converter, its **ADC**, gives 12 bits: 0 to 4095. It does not run to 3.3 V on its own, though. Inside, it compares against a reference of about 1.1 V, so to read more it first scales the input down. That scaling is the **attenuation**, given in decibels (dB), and it sets the range:

| Attenuation | Reads 0 below | Reads 4095 above |
| --- | --- | --- |
| 0 dB | 0.1 V | 1.1 V |
| 2.5 dB | 0.1 V | 1.5 V |
| 6 dB | 0.15 V | 2.2 V |
| 11 dB, the default | 0.15 V | 3.1 V |

### Scene: adc (volts: 1.65, atten: 11db, board: esp32)

The knob in the middle gives 1.65 V. At 11 dB that is (1.65 - 0.15) / (3.1 - 0.15) x 4096 = 2082. Pick 0db and the same 1.65 V pins the reading at 4095, because that range ends at 1.1 V.

Between the two ends the reading climbs in a nearly straight line. Near the ends it flattens: anything under about 0.15 V reads 0, and anything from about 3.1 V to 3.3 V reads 4095. A knob turned all the way does not reach the last few millivolts.

A smaller range spreads the 4096 steps over fewer volts. At 11 dB one step is (3.1 - 0.15) / 4096 = 0.72 mV. At 0 dB it is 1.0 / 4096 = 0.24 mV, three times finer for a signal under 1.1 V.

`analogSetPinAttenuation(pin, ADC_11db)` sets the range for one pin. `analogRead(pin)` gives the raw count, and `analogReadMilliVolts(pin)` gives millivolts, using the range and the calibration written into each chip at the factory. Use millivolts whenever the voltage itself matters.

The ESP32 has two converters. **ADC1** is on GPIO 32 to 39. **ADC2** is on GPIO 0, 2, 4, 12 to 15 and 25 to 27, and the Wi-Fi radio uses it, so it reads nothing while Wi-Fi is on.

### Good practice

- Put analog inputs on ADC1, GPIO 32 to 39, so they still read once the sketch joins Wi-Fi.
- Set the attenuation for the range you need, and keep the signal away from both ends of it.
- Read volts with `analogReadMilliVolts`, which allows for each chip's calibration.
- Bring any voltage above 3.1 V into range with a divider, worked out at the highest voltage it can reach.
- Average a few readings. A real ESP32 reading wanders by a few counts from one read to the next.

### Scene: divider (volts: 5, r1: 10k, r2: 10k)

Two 10 kOhm resistors halve the 5V pin to 2.5 V, inside the 11 dB range. Slide the volts up: past 6.2 V the middle passes 3.1 V and the reading stops at the top.

### The deeper idea

The attenuation is a divider inside the chip in front of the converter: 11 dB is about a quarter of the voltage in, which turns 3.1 V into about the 1.1 V the converter compares against. Decibels compare two voltages on a log scale, 20 x log10(V1 / V2), and 20 x log10(3.1 / 1.1) = 9 dB. So the names are labels for the chip's four settings, not exact measurements.

## Wire

- Knob's left leg -> GND.
- Knob's right leg -> 3V3.
- Knob's middle leg (the wiper) -> VP.

VP is GPIO 36, on ADC1 and input only, so it is made for this. The knob is a 10 kOhm divider across 3.3 V: in the middle the wiper sits at 3.3 / 2 = 1.65 V, and only 3.3 V / 10000 Ohm = 0.33 mA flows through it.

## Code

```cpp
const int KNOB_PIN = 36;
analogSetPinAttenuation(KNOB_PIN, ADC_11db);
```

The widest range, 0.15 to 3.1 V, for a knob that swings across the whole supply. 11 dB is the default, and saying so keeps it clear.

```cpp
for (int i = 0; i < SAMPLES; i++) {
  rawSum += analogRead(KNOB_PIN);
  mvSum += analogReadMilliVolts(KNOB_PIN);
}
```

Sixteen readings are summed and divided by sixteen, which smooths the wander a real chip has.

```cpp
Serial.printf("raw: %d, mV: %d\n", raw, mv);
```

Both numbers, named, so the serial plotter draws them as two lines.

## Simulate

Run it with the knob in the middle: it prints `raw: 2082, mV: 1650`. That is the 2082 the drawing in Learn works out, and 1650 mV. Turn the knob all the way down and mV stops at 150, the bottom of the range. Turn it all the way up and it stops at 3100 with raw at 4095, though the wiper is at 3.3 V. Change `ADC_11db` to `ADC_0db` and the middle of the knob reads 4095: 1.65 V is above the 1.1 V that range ends at.

The check reads mV in the plotter and wants five or more values from 1600 to 1700. The simulator runs your code, not the real chip: its converter is the straight line in the table, and a real one wanders a little and bends near the ends.

## Build

Wire the knob, flash the lesson and open the serial plotter at 115200 baud. Turn the knob slowly from end to end and watch both lines. If the reading jumps about with nothing touched, check the knob's middle leg is in VP, not VN beside it. If it never goes above 0, check the right leg is on 3V3.

## Try it

Three readings: a voltage above the range, a reading in percent, and what Wi-Fi does to ADC2. The first and third have circuits of their own.

## Done

You read the ESP32's 12-bit ADC, set its range with the attenuation, read millivolts with the chip's calibration, and kept the input on ADC1 so Wi-Fi leaves it alone. Next, the touch pins, which read a finger with no button at all.
