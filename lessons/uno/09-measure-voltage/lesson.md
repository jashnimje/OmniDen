---
id: uno-09
track: uno
number: 9
title: Measure a voltage
plan: 9
board: uno
goal: Read the voltage from a two-resistor divider on A0, print it in volts, and confirm it with a multimeter.
parts:
  - {name: 10 kOhm resistor, kind: resistor, count: 2}
  - {name: Multimeter}
safety: >-
  Set the multimeter to DC volts with the red lead in the V socket before you
  touch the probes to the circuit. A lead left in the A or mA socket is a
  short circuit across whatever you probe. In the knob exercise the middle
  leg goes to A0 only: with the middle leg on 5V or GND, turning the knob to
  one end joins 5V straight to GND.
datasheet: ATmega328P datasheet, section 24 "Analog-to-Digital Converter", the parts on the analog input circuitry and the ADC conversion result.
check:
  kind: plot
  run_ms: 2500
  value: volts
  min: 2.35
  max: 2.65
  samples: 4
  prompt: Open the serial monitor at 9600 baud. The board prints about 2.50 volts twice a second.
quiz:
  - question: The Uno's ADC is 10 bits. What does analogRead return for 0 V to 5 V?
    choices: [0 to 255, 0 to 1023, 0 to 5000]
    answer: 1
    why: 10 bits give 2 to the power 10 = 1024 steps, numbered 0 to 1023, so one step is 5 V / 1024 = 4.9 mV.
  - question: A 10 kOhm resistor runs from 5 V to A0 and a 4.7 kOhm one from A0 to GND. What is the voltage on A0?
    choices: [1.60 V, 3.40 V, 2.50 V]
    answer: 0
    why: The bottom resistor gets its share of the total, 5 V x 4.7 / (10 + 4.7) = 1.60 V.
  - question: The board's 5 V is really 4.85 V. What does the sketch print for the 10 kOhm and 10 kOhm divider?
    choices: [2.43 V, 2.50 V, 2.58 V]
    answer: 1
    why: The divider gives half of 4.85 V, and the ADC measures against the same 4.85 V, so the reading is still half scale, 512, and prints 2.50. The meter would show 2.43 V.
---

## Learn

The pins so far were digital: high or low, nothing between. Pins A0 to A5 can also measure a voltage. Inside the chip is an **ADC**, an analog-to-digital converter, which turns the voltage on a pin into a number. `analogRead(A0)` returns that number.

The Uno's ADC is **10-bit**: it splits 0 to 5 V into 2 to the power 10 = 1024 steps, numbered 0 to 1023. One step is 5 V / 1024 = 4.88 mV, about 4.9 mV. 0 V reads 0, 2.5 V reads 512, and anything from 4.995 V up reads 1023.

### Scene: adc (volts: 2.5)

Drag the voltage on the pin and watch the reading follow it, one step for every 4.9 mV.

To turn the number back into volts, multiply by the size of a step:

```text
volts = reading x 5.0 / 1024
```

To have something to measure, make a **voltage divider**: two resistors in a line from 5 V to GND. The same current flows through both, so each one drops a share of the 5 V in proportion to its resistance. The voltage where they meet is

```text
Vout = 5 V x R_bottom / (R_top + R_bottom)
```

With 10 kOhm on top and 10 kOhm below, Vout = 5 V x 10 / 20 = 2.50 V. The current through both is 5 V / 20000 Ohm = 0.25 mA, so the divider wastes almost nothing.

### Scene: divider (volts: 5, r1: 10k, r2: 10k)

R1 is the top resistor and R2 the bottom one, and the point between them goes to A0. Drag either one and watch the middle move: a bigger bottom resistor takes a bigger share of the 5 V.

### The deeper idea

Real resistors are within 5 % of their value. In the worst case the top one is 10.5 kOhm and the bottom one 9.5 kOhm: 5 V x 9.5 / 20 = 2.375 V. The other way round gives 2.625 V. So a real board prints anything from about 2.37 to 2.62, and the check takes 2.35 to 2.65.

The ADC measures against its **reference**, which on the Uno is the board's own 5 V. A USB port often gives 4.8 to 5.1 V instead of 5.00 V. A divider from that same 5 V moves with it, so the reading stays at 512 and the sketch still prints 2.50. A divider like this is **ratiometric**: it reports a share of the supply, not volts. The multimeter reports real volts, so if the 5V pin measures 4.85 V, the meter shows 2.43 V on A0 while the sketch prints 2.50. Put your measured 5 V in place of `5.0` in the sketch and the two agree.

The ADC is happiest with a source of 10 kOhm or less: it charges a small capacitor inside on every reading. Two 10 kOhm resistors in a divider look like 10 kOhm and 10 kOhm side by side, 5 kOhm, which is fine. A divider of two 1 MOhm resistors would read low and jumpy.

## Wire

- 5V -> 10 kOhm resistor -> the middle row.
- The middle row -> 10 kOhm resistor -> GND.
- The middle row -> A0.

Put the two resistors end to end in one breadboard row so their meeting point has a strip of its own, and run the A0 wire from that strip. Any of A0 to A5 would work. A0 is the first.

To check with the multimeter, set it to DC volts, put the black probe on GND and the red one on the middle row. It should read close to half of what it reads on the 5V pin.

## Code

```cpp
int raw = analogRead(SENSE_PIN);
```

Reads A0 and returns 0 to 1023. One reading takes about 0.1 ms.

```cpp
float volts = raw * 5.0 / 1024.0;
```

Turns steps into volts. Write `5.0` and `1024.0`, not `5` and `1024`: with whole numbers on both sides, C++ divides as whole numbers and throws the fraction away, so 512 x 5 / 1024 would come out as 2.

```cpp
Serial.print("volts: ");
Serial.println(volts, 2);
```

Prints the value with two decimals, such as `volts: 2.50`. The `name: value` shape is what the plotter reads, so the same line shows as a graph. The print runs every 500 ms on the `millis()` pattern from lesson 08.

## Simulate

Run it and open the serial monitor: it prints `volts: 2.50` twice a second. Open the plotter to see a flat line at 2.5. Probe the middle row with the simulator's meter to see the same 2.50 V. Change one resistor to 4.7 kOhm and run again to see the number move.

The check runs for 2.5 s and needs four or more `volts` values, every one from 2.35 to 2.65.

## Build

Wire it, flash it and open the serial monitor at 9600 baud. Then measure the middle row and the 5V pin with the multimeter. If the sketch prints 0.00, the top resistor is missing or not on 5V. If it prints 4.99 or 5.00, the bottom resistor is missing or not on GND. If the numbers jump about, the A0 wire is on the wrong row or a leg is loose in the breadboard.

## Try it

First predict a new divider, then swap the bottom resistor for a knob and for a light sensor.

## Done

You read an analog voltage with the 10-bit ADC, turned steps into volts, and built and measured a voltage divider, including why a real one lands within about an eighth of a volt of the sum. Next, a motion sensor gives the board its first real-world input.
