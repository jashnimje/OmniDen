---
id: esp32-05
track: esp32
number: 5
title: The DAC makes a real voltage
board: esp32
goal: Set a steady voltage between 0 and 3.3 V with the ESP32's DAC, work out the number for the voltage you want, and read it back with the ADC.
parts:
  - {name: Jumper wire}
  - {name: Multimeter}
datasheet: ESP32 datasheet, "Digital-to-Analog Converter (DAC)", and the DAC chapter of the Technical Reference Manual.
check:
  kind: meter
  run_ms: 1500
  measure: volts
  between: [board.IO25, board.GND]
  at_ms: 1250
  min: 1.55
  max: 1.75
  prompt: >-
    Set the meter to DC volts, red probe on IO25 and black on GND. The
    reading steps every half second: 0, about 0.83, 1.65, 2.47 and 3.29 V.
    Read it while the serial monitor shows DAC 128.
quiz:
  - question: What voltage does dacWrite(25, 64) give, near enough?
    choices: [About 0.25 V, About 0.83 V, About 1.65 V]
    answer: 1
    why: 3.3 V x 64 / 256 = 0.825 V. 64 is a quarter of the 256 steps, so it is a quarter of 3.3 V.
  - question: The DAC writes 255, which is about 3.29 V. Why does IO34 read it back as 3100 mV?
    choices:
      - The DAC is broken
      - At 11 dB the ADC reads nothing above about 3.1 V, so it stops there
      - The jumper drops 0.2 V
    answer: 1
    why: The ADC's widest range ends at about 3.1 V, as lesson 3 showed. The meter reads the 3.29 V that is really there.
  - question: Why should the DAC feed an input rather than an LED or a speaker?
    choices:
      - It can only give a small current, so a load pulls its voltage down
      - It only works at night
      - It gives too much current
    answer: 0
    why: The DAC is weak. In the simulator it has 1 kOhm behind it, so even a 10 kOhm load pulls 1.65 V down to 1.5 V. A speaker needs an amplifier.
---

## Learn

PWM, from lesson 2, does not make a voltage in between.

### Scene: pwm (duty: 50, hz: 5000, board: esp32)

At 50 % the pin is at 3.3 V half the time and 0 V the rest. Only the average is 1.65 V. An LED or a motor smooths that out, but a circuit that measures the voltage sees it jump.

A **DAC**, a digital-to-analog converter, makes the voltage itself: a steady level that stays put. The ESP32 has two, on GPIO 25 and 26. Each takes 8 bits, a number from 0 to 255, and gives about:

V = 3.3 V x value / 256

So each step is 3.3 / 256 = 12.9 mV, 128 gives 1.65 V, and 255 gives 3.29 V, the top. `dacWrite(25, 128)` sets it, and the pin holds that voltage until the next `dacWrite`.

### Scene: dac (shape: steady, value: 128)

dacWrite with 128 holds the pin at 1.65 V, a flat line. Slide the value to see the level move in steps of 12.9 mV.

The DAC is **weak**: it gives only a small current. It is meant to feed an input, such as an ADC pin, an amplifier or a comparator, which takes almost no current. A load pulls its voltage down. The simulator puts 1 kOhm behind it, so with a 10 kOhm resistor to GND the two make a divider:

### Scene: divider (volts: 1.65, r1: 1k, r2: 10k)

R1 is the 1 kOhm inside the DAC and R2 the 10 kOhm load, so the pin drops from 1.65 V to 1.65 x 10 / 11 = 1.5 V. Slide R2 up to see a light load leave the voltage almost where it was. The real DAC is weak too, and its datasheet promises no current at all.

To see what the DAC gives, this lesson feeds it straight into IO34, an ADC1 input, with one jumper, and reads it back. That also shows where the ADC stops: the DAC's 0 V reads as 150 mV and its 3.29 V as 3100 mV, the ends of the ADC's 11 dB range.

### Scene: adc (volts: 3.29, atten: 11db, board: esp32)

The DAC's top, 3.29 V, is past the 3.1 V the ADC reads at 11 dB, so the reading sticks at 4095. Slide the volts down to 3.1 V and below to see it come off the end.

### Good practice

- Feed the DAC only into an input or an amplifier, never straight into an LED, a speaker or a motor.
- Work out the value from the voltage you want, then check it with the meter: the DAC is close to the sum, not exact, and each chip differs by a few tens of millivolts.
- Measure a voltage near 0 V or 3.3 V with the meter, not the ADC, which cannot see the last 0.15 V at either end.
- Keep GPIO 25 and 26 free when a project needs the DAC. They are the only DAC pins, and they are on ADC2, so they cannot read analog while Wi-Fi is on.

### The deeper idea

A waveform is a list of DAC values played out in time. A triangle is a count up and back down. A sine wave comes from a table of 32 or 64 values worked out once from `sin()`, played out with a fixed delay between them. 32 values every 0.5 ms make one cycle in 16 ms, 62.5 Hz. The ESP32 can play values far faster than `delay` allows, which is how it plays speech and simple sound through an amplifier.

### Scene: dac (shape: sine, points: 32, step_ms: 0.5)

Two cycles of the 32-value sine: 16 ms each, 62.5 Hz. Each value is held until the next, so the wave is a staircase of 12.9 mV steps. Switch to triangle for the count up and back down.

The DAC and PWM on one pin do not mix: attaching LEDC to GPIO 25 takes the pin from the DAC, and `dacDisable(25)` hands it back to the rest of the chip.

## Wire

- IO25 -> IO34, with one jumper.

That is the whole circuit. IO25 is the first DAC channel, and IO34 is an input-only ADC1 pin, which takes almost no current, so it reads the DAC without loading it. The meter goes between IO25 and GND.

## Code

```cpp
const int LEVELS[] = {0, 64, 128, 192, 255};
const int LEVEL_COUNT = sizeof(LEVELS) / sizeof(LEVELS[0]);
```

Five values, a quarter of the range apart. `sizeof` gives sizes in bytes, so the whole list's size over one value's size is how many values it holds.

```cpp
dacWrite(DAC_PIN, LEVELS[i]);
delay(10);
Serial.printf("DAC %d: %d mV\n", LEVELS[i], analogReadMilliVolts(READ_PIN));
```

Set the voltage, give it 10 ms to settle, and read it back in millivolts on IO34.

## Simulate

Run it. Every half second the serial monitor shows the next step: `DAC 0: 150 mV`, `DAC 64: 825 mV`, `DAC 128: 1650 mV`, `DAC 192: 2475 mV` and `DAC 255: 3100 mV`. The middle three match 3.3 x value / 256. The two ends are the ADC stopping, not the DAC: put the meter probe on IO25 during DAC 255 and it reads 3.29 V. Add a 10 kOhm resistor from IO25 to GND and watch DAC 128 drop to about 1.5 V.

The check reads the meter between IO25 and GND at 1.25 s, during DAC 128, and wants 1.55 to 1.75 V. The simulator's DAC is the straight line of the sum. A real one is close to it, a little off near the ends.

## Build

Put one jumper from IO25 to IO34, flash the lesson and open the serial monitor at 115200 baud. Then put the meter's red probe on IO25 and its black probe on GND, and watch it step every half second. If the serial numbers stay near 0, the jumper is on the wrong pin: IO25 and IO34 are both on the left header, four pins apart.

## Try it

Three things to make with the DAC: one exact voltage, a waveform and both channels at once. The third has its own circuit.

## Done

You made a steady voltage with the DAC, worked out the number for it, and read it back with the ADC, which showed both the DAC's steps and the ADC's ends. Next, the ESP32 joins Wi-Fi, with the password kept out of the sketch.
