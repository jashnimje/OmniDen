---
id: foundations-05
track: foundations
number: 5
title: Measuring with the multimeter
board: uno
goal: Measure volts across a part, current in series, and resistance and continuity with the power off, without ever putting the meter on current across a supply.
parts:
  - {name: 220 Ohm resistor, kind: resistor}
  - {name: Red LED, kind: led}
  - {name: Multimeter}
safety: >-
  With the red lead in the mA or A socket the meter is nearly a plain wire.
  Touching the probes across a supply or a part in that mode is a short
  circuit: it blows the meter's fuse, can damage the meter, and on a battery
  or a big supply it can burn. Measure volts with the red lead in the V
  socket, and move it back there after every current reading.
check:
  kind: meter
  run_ms: 1000
  measure: volts
  between: [led1.anode, led1.cathode]
  min: 1.7
  max: 2.3
  prompt: >-
    Meter on DC volts, red lead in the V socket. Red probe on the LED's long
    leg, black probe on its short leg. Read the volts.
quiz:
  - question: How is the meter connected to measure the current through an LED?
    choices:
      - Across the LED, one probe on each leg
      - In series, in a gap opened in the loop
      - From the LED's long leg to GND
    answer: 1
    why: The current has to flow through the meter to be counted, so the loop is opened and the meter closes it.
  - question: Why measure a resistor's ohms with the power off and one leg out of the circuit?
    choices:
      - The meter sends its own small current, and a supply or other parts in parallel spoil the reading
      - Resistors only have resistance when they are cold
      - The meter only works on resistors with no colour bands
    answer: 0
    why: The meter works out ohms from a current it sends itself. Another voltage, or another path through the circuit, changes that current.
  - question: The resistor reads 3.0 V and the LED 2.0 V. What does the 5V pin read against GND?
    choices: [1.0 V, 3.0 V, 5.0 V]
    answer: 2
    why: The volts across the parts of one loop add up to the supply, 3.0 V + 2.0 V = 5.0 V.
---

## Learn

A **multimeter** measures volts, current and resistance, one at a time. The dial picks which, and the sockets matter as much as the dial:

- **COM** takes the black lead, always.
- **V** (often marked V Ohm with a diode sign) takes the red lead for volts, ohms and continuity.
- **mA** takes the red lead for small currents, up to a few hundred milliamps, through a fuse inside the meter.
- **10A** or **A** takes the red lead for big currents, often with no fuse.

**Volts across a part.** Voltage is always between two points, so the probes go one on each side of the part, with the power on. Red on the side nearer `5V` gives a positive reading. Nothing is unplugged.

### Scene: meter (measure: volts, volts: 5, ohms: 220)

The probes go one each side of the resistor, red on the 5V side, with the power on. Switch to amps and the loop opens between the resistor and the LED for the meter to close it, with the red lead moved to mA. Switch to ohms and the power goes off and one leg comes out.

**Current in series.** Current is what flows through a point, so the meter has to become part of the loop. Power off, red lead to mA, open the loop at one place, put the probes in the gap, power on. On current the meter has almost no resistance, so the loop works as if it were a wire.

### Scene: loop (volts: 5, ohms: 220, color: red, closed: yes)

This is the lesson's loop. The two voltage readouts are what the probes read across the resistor and across the LED, and they add up to the 5 V supply. The current is what the meter reads in a gap in the loop. Open the switch, as you open the loop before a current reading, and the current is 0 everywhere until the meter closes the gap.

**Resistance with the power off.** The meter sends its own tiny current and measures the voltage it makes. Any other voltage in the circuit spoils that, and so do other parts joined across the one you measure. Power off and lift one leg out.

### Scene: meter (measure: ohms, ohms: 220)

On ohms the meter reads the 220 Ohm resistor itself, because the power is off and nothing else is joined across it.

**Continuity** is the beep setting. With the power off, it beeps when the two probes are joined by almost no resistance. It finds a broken jumper wire, a strip that is not joined, or two holes that are joined when they should not be.

### The deeper idea

On volts the meter has a huge resistance inside it, about 10 MOhm, so it takes almost no current and does not change what it measures. On current it has a fraction of an ohm, so it does not change the loop either. That is why they are used in opposite ways: across for volts, in series for current. Swap them and the mistakes are not equal. A meter on volts put in series lets almost nothing through its 10 MOhm, so the LED goes dark, and no harm is done. A meter on current put across a supply is a short circuit, and blows the fuse. Hence the rule: never put the probes across a part or a supply while the red lead is in a current socket.

## Wire

- `5V` -> 220 Ohm resistor (red red brown).
- Resistor's other leg -> LED long leg.
- LED short leg -> `GND`.

On a real board the LED takes about 2.0 V, so the resistor has 5 V - 2.0 V = 3.0 V across it and the current is 3.0 V / 220 Ohm = 13.6 mA, inside the LED's 20 mA rating.

## Code

```cpp
Serial.println("Volts across a part. Current in series. Ohms with the power off.");
```

The `5V` pin lights the LED with any sketch, and the meter does the measuring in this lesson. The sketch prints the three rules.

## Simulate

Run it. The simulator's meter reads about 1.94 V across the LED: its red LED drops 1.8 V plus 10 Ohm, at (5 V - 1.8 V) / (220 Ohm + 10 Ohm) = 13.9 mA, so 1.8 V + 0.0139 A x 10 Ohm = 1.94 V. A real red LED reads about 2.0 V.

The check reads the volts from the LED's long leg to its short leg and wants 1.7 V to 2.3 V, the spread of real red LEDs at this current.

## Build

Before anything else, test the meter: dial to continuity, touch the probes together, and it beeps. Then test a jumper wire the same way. A wire that does not beep is broken inside; throw it out.

Wire the loop, flash the sketch, and measure the LED's volts. If the meter reads a minus sign, the probes are swapped, which does no harm. If it reads 0 V, the LED is shorted by a strip, as in lesson 2. If it reads about 5 V, or minus 5 V with the red probe on the long leg, and the LED is dark, the LED is in backwards and the loop is open at it: the whole 5 V sits across the gap.

## Try it

Three readings of the same loop. The first and the last together show that the volts round a loop add up to the supply.

## Done

You measured volts across a part, current in series, and learned why ohms and continuity need the power off. The meter on current is a wire, so it only ever goes in series. Next, why 5 V into a 3.3 V board's pin damages it, and how a divider brings a 5 V signal down to 3.3 V.
