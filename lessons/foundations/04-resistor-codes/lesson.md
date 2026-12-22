---
id: foundations-04
track: foundations
number: 4
title: Reading resistor colour codes
board: uno
goal: Read a resistor's value and tolerance from its bands, then prove the reading with a voltage divider on A0.
parts:
  - {name: 10 kOhm resistor, kind: resistor}
  - {name: 4.7 kOhm resistor, kind: resistor}
  - {name: Multimeter}
check:
  kind: plot
  run_ms: 2000
  value: volts
  samples: 3
  min: 1.45
  max: 1.75
  prompt: >-
    Open the serial plotter or monitor at 9600 baud and watch volts. Then set
    the meter to DC volts and measure from A0 to GND: the two agree.
quiz:
  - question: What value is a 4-band resistor coloured yellow, violet, red, gold?
    choices: [470 Ohm, 4.7 kOhm, 47 kOhm]
    answer: 1
    why: Yellow is 4 and violet is 7, so 47. Red multiplies by 100, so 4700 Ohm, which is 4.7 kOhm. Gold is the 5 % tolerance.
  - question: A 10 kOhm resistor has a gold band. What can it really measure?
    choices: [Exactly 10000 Ohm, Anywhere from 9500 to 10500 Ohm, Anywhere from 9000 to 11000 Ohm]
    answer: 1
    why: Gold is 5 %, and 5 % of 10000 is 500, so 9500 to 10500 Ohm.
  - question: 5V -> 10 kOhm -> A0 -> 10 kOhm -> GND. What does A0 read?
    choices: [1.25 V, 2.5 V, 5 V]
    answer: 1
    why: Equal resistors take equal shares of the 5 V, so A0 sits halfway, at 5 x 10 / 20 = 2.5 V.
---

## Learn

A resistor is too small to print its value on, so it wears coloured **bands**. Each colour is a digit:

| Colour | Digit | Multiplier | Tolerance |
| --- | --- | --- | --- |
| black | 0 | x 1 | |
| brown | 1 | x 10 | 1 % |
| red | 2 | x 100 | 2 % |
| orange | 3 | x 1 k | |
| yellow | 4 | x 10 k | |
| green | 5 | x 100 k | 0.5 % |
| blue | 6 | x 1 M | 0.25 % |
| violet | 7 | x 10 M | 0.1 % |
| grey | 8 | x 100 M | 0.05 % |
| white | 9 | x 1 G | |
| gold | | x 0.1 | 5 % |
| silver | | x 0.01 | 10 % |

A **4-band** resistor reads digit, digit, multiplier, tolerance. Brown black orange gold is 1, 0, then times 1000: 10000 Ohm, 10 kOhm, at 5 %.

### Scene: resistor-bands (ohms: 10k, tolerance: 5)

The bands come from the value. 10 kOhm is the digits 1 and 0 and a multiplier of 1000, so brown, black, orange, then gold for 5 %. Slide the value and the bands follow: 4k7 is yellow violet red, the lesson's other resistor. Switch to 5 bands to see the extra digit.

A **5-band** resistor adds a third digit for more precision: digit, digit, digit, multiplier, tolerance. Brown black black red brown is 1, 0, 0, times 100: 10000 Ohm again, at 1 %.

### Scene: resistor-bands (ohms: 10k, bands: 5, tolerance: 1)

The same 10 kOhm on 5 bands, at 1 %: brown black black red, then brown for the tolerance. At 1 % it may be anything from 9.9 kOhm to 10.1 kOhm, where the 4-band one at 5 % may be 9.5 kOhm to 10.5 kOhm.

The **tolerance** band says how far the real value may be from the printed one. It usually stands a little apart from the others, and is often gold or silver, which no first band can be. Hold the resistor with the tolerance band on the right and read from the left.

Bands are easy to misread: red and orange, brown and red, and violet and blue look alike under a dim light. So prove the reading. The meter on its Ohm setting reads a resistor out of the circuit with the power off. The Uno can prove it too, with a **voltage divider**.

### The deeper idea

A divider is two resistors in series across the supply. One current flows through both, I = 5 V / (R1 + R2), and each takes a share of the voltage in proportion to its resistance. The voltage at the middle, across the lower resistor R2, is:

V = 5 V x R2 / (R1 + R2) = 5 x 4.7 / (10 + 4.7) = 5 x 4.7 / 14.7 = 1.60 V

### Scene: divider (r1: 10k, r2: 4k7)

Out sits at 1.60 V, 32 % of the supply. Slide R2 down to 470 Ohm, a multiplier band read one step low, and Out falls to about 0.22 V. Slide R1 down to 1k and Out climbs to about 4.1 V.

Tolerance moves that answer. At the worst, the 4.7 kOhm is 5 % low (4465 Ohm) and the 10 kOhm 5 % high (10500 Ohm): 5 x 4465 / 14965 = 1.49 V. The other way round: 5 x 4935 / 14435 = 1.71 V. Any reading from 1.49 V to 1.71 V means the bands were read right. A misread band is a factor of ten out, or a wrong digit, which lands far outside that range.

## Wire

- `5V` -> 10 kOhm resistor (brown black orange gold).
- The 10 kOhm resistor's other leg -> 4.7 kOhm resistor (yellow violet red gold), in the same strip, and that strip -> `A0`.
- The 4.7 kOhm resistor's other leg -> `GND`.

The divider draws 5 V / 14700 Ohm = 0.34 mA, so neither resistor gets warm.

## Code

```cpp
float volts = analogRead(SENSE_PIN) * SUPPLY_VOLTS / 1023.0;
Serial.print("volts: ");
Serial.println(volts, 2);
```

### Scene: adc (volts: 1.6, board: uno)

The ADC turns 1.60 V into about 327, and 327 x 5.0 / 1023 = 1.60 V. Two decimal places is as fine as the ADC can tell: one step is about 0.005 V.

## Simulate

Run it and open the serial plotter: `volts` sits at 1.60, with the resistors at exactly their printed values.

The check wants three readings of `volts`, each from 1.45 to 1.75. That covers both resistors 5 % off in either direction, and a little more for the ADC. The Uno measures against its own supply, so the printed volts do not move when USB gives a little under 5 V: both the divider and the ADC scale with it.

## Build

Before wiring, read each resistor's bands and write the value down. Then check it with the meter: Ohm setting, power off, resistor out of the breadboard, one probe on each leg. Do not hold both legs with your fingers while measuring: the meter then reads your body in parallel with the resistor, and a large resistor reads low.

Wire the divider, flash the sketch and open the serial plotter. Measure from `A0` to `GND` with the meter on DC volts too. On a supply of exactly 5 V the two agree to within about 0.02 V. On a lower supply the meter reads a little less than the Uno: both resistors share the lower voltage, while the sketch still assumes 5.0.

If `volts` reads about 0.22 or 4.1, a resistor is ten times off: read its multiplier band again. If it reads 0 or 5, one end of the divider is not on its rail. If it jumps about, `A0` is not joined to the middle strip.

## Try it

Three changes. Each time, do the divider sum before you run it.

## Done

You read 4-band and 5-band resistors, used the tolerance band to know how far the value can drift, and proved a reading with a voltage divider. Next, the multimeter in full: volts across a part, current in series, and resistance with the power off.
