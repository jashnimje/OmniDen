---
id: foundations-06
track: foundations
number: 6
title: 3.3 V and 5 V boards
board: uno
goal: Say why a 5 V signal damages a 3.3 V pin, and build a divider that brings pin 7's 5 V down to 3.3 V, measured on A0.
parts:
  - {name: 1 kOhm resistor, kind: resistor, count: 3}
  - {name: 4.7 kOhm resistor, kind: resistor}
  - {name: 10 kOhm resistor, kind: resistor}
  - {name: Multimeter}
safety: >-
  The ESP32, ESP32-S3, Pico W, ESP-01 and the HC-05's RX pin are 3.3 V
  parts. Never wire an Uno pin, or anything else at 5 V, straight to one of
  their pins: most 3.3 V chips take at most about 3.6 V on a pin, and 5 V can
  damage the pin or the whole chip at once. Every 5 V signal into a 3.3 V
  pin goes through a divider or a level shifter. In this lesson only the
  Uno is wired, and A0 stands in for the 3.3 V pin. For the current
  reading, never touch the meter's probes across 5V and GND while its red
  lead is in the mA socket: that is a short that blows its fuse.
check:
  kind: plot
  run_ms: 2000
  value: volts
  samples: 3
  min: 3.15
  max: 3.5
  prompt: >-
    Open the serial plotter or monitor at 9600 baud and watch volts. Check it
    with the meter on DC volts from A0 to GND.
quiz:
  - question: Pin 7 at 5 V feeds 1 kOhm on top and 2 kOhm below. What is the middle?
    choices: [1.67 V, 2.5 V, 3.33 V]
    answer: 2
    why: The lower resistor takes its share of the total, 5 V x 2000 / 3000 = 3.33 V.
  - question: Can the same divider carry a 3.3 V board's output up to 5 V for the Uno?
    choices:
      - Yes, it works both ways
      - No, a divider only ever makes a voltage smaller
      - Yes, if the resistors are swapped
    answer: 1
    why: A divider takes a share of what goes in, so it can only bring a voltage down. Luckily the Uno reads 3.3 V as HIGH without help.
  - question: Why does 5 V harm a 3.3 V pin?
    choices:
      - It makes the pin read the wrong level, nothing more
      - The pin's protection diode starts to conduct above about 3.6 V and current pours into the chip
      - 5 V signals are too fast for a 3.3 V chip
    answer: 1
    why: Above its supply plus a few tenths of a volt, the pin's protection diode turns on, and a 5 V output can push tens of milliamps through it.
---

## Learn

The Uno is a **5 V board**: its chip runs on 5 V, a `HIGH` output is about 5 V, and its inputs take up to 5 V. Many boards are **3.3 V boards**: the ESP32, the ESP32-S3, the Pico W and the ESP-01 run their chips on 3.3 V, and so does the HC-05 Bluetooth module's RX (receive) pin. Their pins give 3.3 V for HIGH and take at most about 3.6 V.

Inside every chip pin is a **protection diode** to the chip's own supply. A diode lets current through one way only, once the voltage across it is more than about 0.3 to 0.6 V. On a 3.3 V chip, a pin pushed above about 3.6 V turns that diode on, and the current flows through it into the chip's 3.3 V supply. An Uno pin at 5 V can push tens of milliamps that way. That is enough to damage the pin, and it can lift the whole chip's supply above its rating.

So a 5 V signal into a 3.3 V pin always goes through a **level shifter**. For a signal going one way, from 5 V down to 3.3 V, a voltage divider is enough: 1 kOhm on top and 2 kOhm below give 5 V x 2 / 3 = 3.33 V. The same divider protects the HC-05's RX pin later, in the Uno track.

### Scene: level-shift (mode: divider, r1: 1k, r2: 2k)

With the divider the 3.3 V pin gets 3.33 V, under the 3.6 V it takes, and still reads HIGH. Switch to direct and the pin gets the whole 5 V. Switch to shifter and a level-shifter module gives the pin its own 3.3 V high.

The other direction needs no divider. A 3.3 V output into an Uno pin is safe, and the Uno reads it as `HIGH`: the ATmega328P reads anything above 0.6 x 5 V = 3.0 V as high.

### Scene: input-thresholds (volts: 3.3)

The Uno reads anything below 0.3 x 5 V = 1.5 V as LOW and anything above 0.6 x 5 V = 3.0 V as HIGH. A 3.3 V output lands in the HIGH band. Between 1.5 V and 3.0 V the pin may read either, so a signal must never sit there. Slide the voltage past 5.5 V to see where the pin is damaged.

### Good practice

- Keep 3.3 V parts on their own rail pair, labelled 3.3 V, apart from the 5 V rails.
- Every signal from a 5 V board into a 3.3 V input goes through a level shift: a divider like this one for a slow signal, a level-shifter module for a fast or two-way one.
- Check a module's voltage on its datasheet before you wire it, not from its looks.

### The deeper idea

A divider is not free. It draws current all the time the signal is high: here 5 V / 3000 Ohm = 1.7 mA, from a pin rated 20 mA, which is fine. Bigger resistors draw less, but they also charge the far pin's small capacitance more slowly, so the edges of a fast signal round off. 1 kOhm and 2 kOhm stay sharp at the serial speeds these lessons use. A divider also loses its sum when the pin it feeds draws current, which an input pin hardly does.

A divider only works one way, high to low. For a line that goes both ways, such as I2C, a level-shifter module with a transistor per line does the job.

## Wire

- Pin 7 -> 1 kOhm resistor (brown black red).
- That resistor's other leg -> `A0`, and the same strip -> the next 1 kOhm resistor.
- The second 1 kOhm -> the third 1 kOhm, in series, making 2 kOhm.
- The third 1 kOhm's other leg -> `GND`.

2 kOhm is not one of the common kit values, so two 1 kOhm in series make it: 1000 + 1000 = 2000 Ohm. Pin 7 gives 5 V / 3000 Ohm = 1.7 mA. `A0` stands in for the 3.3 V board's pin and reads what it would get.

## Code

```cpp
pinMode(SIGNAL_PIN, OUTPUT);
digitalWrite(SIGNAL_PIN, HIGH);
```

Pin 7 plays the 5 V signal, held high.

```cpp
float volts = analogRead(SENSE_PIN) * SUPPLY_VOLTS / 1023.0;
```

Reads the shifted voltage, as in lesson 4.

## Simulate

Run it and open the serial plotter: `volts` sits at about 3.31. The simulator's pin has about 25 Ohm inside it, so the sum is 5 V x 2000 / 3025 = 3.31 V, a hair under the ideal 3.33 V. A real board reads close to 3.3 V too.

The check wants three readings of `volts`, each from 3.15 V to 3.5 V. Resistors 5 % off in the worst directions give 3.22 V to 3.44 V, so the range holds a real board, and everything in it is under the 3.6 V a 3.3 V pin takes.

## Build

Wire the three resistors, flash the sketch and open the serial plotter. Measure `A0` to `GND` with the meter as well. If you have only 2.2 kOhm to hand, 1 kOhm over 2.2 kOhm gives 5 x 2.2 / 3.2 = 3.44 V, which is still safe.

If `volts` reads about 1.67, the divider is upside down: the 1 kOhm is at the bottom and the 2 kOhm at the top. Swap them before this divider ever goes near a 3.3 V board.

### Scene: divider (r1: 1k, r2: 2k)

Set R1 to 2k and R2 to 1k, the upside-down divider, and Out drops from 3.33 V to 1.67 V.

When the real 3.3 V board arrives, measure the divider's output with the meter before you connect it. That habit saves boards.

## Try it

Three checks on the shifter: the low level, a divider that draws less, and what the divider costs the pin.

## Done

You learned why 5 V into a 3.3 V pin damages it, that a 3.3 V output into the Uno is safe, and built a divider that turns a 5 V signal into 3.3 V. Next, reading a datasheet to pick the right resistor for an LED.
