---
id: foundations-07
track: foundations
number: 7
title: Reading a datasheet
board: uno
goal: Read an LED's forward voltage, forward current and absolute maximum, and the ATmega328P's pin limits, then pick a resistor for a blue LED and prove the current with the meter.
parts:
  - {name: 220 Ohm resistor, kind: resistor}
  - {name: Blue LED, kind: led}
  - {name: Red LED, kind: led}
  - {name: Multimeter}
safety: >-
  The current reading puts the meter's red lead in the mA socket, where the
  meter is nearly a plain wire. Never touch the probes straight across 5V
  and GND in that mode: it is a short circuit that blows the meter's fuse.
  Move the red lead back to the V socket after every current reading.
datasheet: >-
  A 5 mm blue LED datasheet, the Absolute Maximum Ratings and Electrical
  Characteristics tables. Then the ATmega328P datasheet, Electrical
  Characteristics: Absolute Maximum Ratings and the DC Characteristics notes
  on pin current.
check:
  kind: meter
  run_ms: 1000
  measure: current_ma
  through: led1
  min: 6
  max: 11.5
  prompt: >-
    Meter on DC mA, red lead in the mA socket. Unplug the wire from the blue
    LED's short leg to GND and put the meter in its place. Read the current.
quiz:
  - question: An LED's absolute maximum forward current is 30 mA. What should you design for?
    choices: [30 mA, 35 mA, 10 to 20 mA]
    answer: 2
    why: An absolute maximum is the edge of damage, never a working point. Design well inside the recommended current.
  - question: The sum gives 190 Ohm. Which resistor do you fit?
    choices: [150 Ohm, 220 Ohm, Either, they are both close]
    answer: 1
    why: Round up. A bigger resistor gives a little less current, which is safe; a smaller one gives more than you designed for.
  - question: What does the ATmega328P datasheet give as the absolute maximum current on one I/O pin?
    choices: [20 mA, 40 mA, 200 mA]
    answer: 1
    why: 40 mA per pin is the absolute maximum. 20 mA is the current the datasheet's output voltages are given at, so it is the one to design to. 200 mA is the limit through the chip's VCC and GND pins.
---

## Learn

A **datasheet** is the maker's description of a part: what it is, how to wire it, and the numbers it is guaranteed to meet. Every part has one, and reading it is the skill that makes every new part easy. Three kinds of number matter most.

**Absolute maximum ratings** are the edge of damage. Go past one even for a moment and the part may fail, now or later. They are never a working point. A typical 5 mm blue LED lists:

- continuous forward current: 30 mA
- peak forward current: 100 mA, only in short pulses
- reverse voltage: 5 V
- power: about 100 mW

**Electrical characteristics** are what the part does in normal use, often as a minimum, a typical and a maximum:

- forward voltage: 3.2 V typical at 20 mA, 3.6 V at most
- the current the brightness is measured at: 20 mA

**Graphs** fill the gaps. The curve of forward current against forward voltage shows a blue LED at about 3.1 V at 10 mA.

Pick a working current well inside the ratings. About 10 mA is bright enough for an indicator and leaves plenty of margin. Then the resistor is the lesson 3 sum: R = (5 V - 3.1 V) / 0.010 A = 190 Ohm. 190 Ohm is not a value resistors are sold in, so take the next one up in the kit, **220 Ohm**, which gives (5 V - 3.1 V) / 220 Ohm = 8.6 mA.

The board has a datasheet too. The ATmega328P's absolute maximum is 40 mA on any one I/O pin, and 200 mA through its VCC and GND pins together. Its DC characteristics give the output voltage at 20 mA, so 20 mA per pin is the number to design to. A blue LED at 8.6 mA is well inside both.

### Scene: led-resistor (ohms: 220, color: blue, board: uno)

Here the blue LED is lit from an Uno pin, as in exercise 2, with the pin's 20 mA rating beside the current. Slide the resistor down and watch the current pass 20 mA, then 40 mA: that is the resistor rounded down far too far. The drawing uses the simulator's pin and blue LED: the pin sags to 4.8 V under load and the LED takes 3.02 V, so it shows 8.1 mA where the datasheet sum gives 8.6 mA.

### Good practice

- Design to the rated current, 20 mA a pin, not the absolute maximum of 40 mA.
- Mind the shared limits too: about 100 mA for each group of pins that the notes under the DC characteristics list, and 200 mA for the whole chip.
- Round a resistor up to the next value you have, never down, so the current comes out under the target.

### The deeper idea

Check the worst case, not only the typical one. If this blue LED drops only 2.9 V, the current is (5 V - 2.9 V) / 220 Ohm = 9.5 mA. If USB gives 5.25 V and the resistor is 5 % low (209 Ohm): (5.25 V - 2.9 V) / 209 Ohm = 11.2 mA. Every case stays far from the LED's 30 mA, and under the 20 mA an I/O pin is designed for, should one drive the LED instead. That is what rounding the resistor up buys you.

Datasheets also say what a part needs that is easy to miss: the pin numbering seen from which side, a capacitor next to the supply pin, a warm-up time. Read the first page, the absolute maximums, the electrical characteristics, and the pin diagram before wiring any new part.

## Wire

- `5V` -> 220 Ohm resistor (red red brown).
- Resistor's other leg -> blue LED long leg.
- Blue LED short leg -> `GND`.

On a real board this gives about 8.6 mA.

## Code

```cpp
Serial.println("1.9 V across 220 Ohm is 8.6 mA, under the LED's 20 mA.");
```

The `5V` pin lights the LED. The sketch prints the sum: the resistor has 5 V - 3.1 V = 1.9 V across it, and 1.9 V / 220 Ohm = 8.6 mA. Its last two lines make pin 9 a 5 V output, ready for exercise 2, so you can try a pin as the supply without writing any code. The Uno track's first lesson explains them.

## Simulate

Run it. The simulator's meter reads about 8.9 mA through the LED. Its blue LED drops 2.9 V plus 15 Ohm inside it, so (5 V - 2.9 V) / (220 Ohm + 15 Ohm) = 8.9 mA. A real one reads about 8.6 mA.

The check reads the meter's current through the blue LED and wants 6 to 11.5 mA, which holds the simulator, a real LED anywhere from 2.9 V to 3.3 V, and a USB supply from 4.75 V to 5.25 V.

## Build

Find the datasheet for your own LEDs if you can, and read their forward voltage before you trust these numbers. Then wire the loop and measure the current in series.

Blue LEDs are easily damaged by static and by reverse voltage: their absolute maximum reverse voltage is only 5 V. Touch something grounded before handling them, and never put one backwards across more than 5 V.

If the current is far above 11 mA, the resistor is not 220 Ohm: read its bands again or measure it with the power off. If the LED is dark, it is in backwards. A blue LED on a 3.3 V board's supply is dim or dark through a resistor, since 3.3 V leaves almost nothing for the resistor; that is one more reason to read the forward voltage first.

## Try it

Three uses of the datasheet: another LED, a pin as the supply, and the forward voltage graph read at a lower current.

## Done

You read absolute maximums, electrical characteristics and the forward voltage graph, rounded the resistor up to a standard value, and checked the result against the LED's and the ATmega328P's limits. Next, the rules for mains electricity, before any project ever comes near it.
