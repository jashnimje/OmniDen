---
id: foundations-03
track: foundations
number: 3
title: "Ohm's law: V = I x R"
board: uno
goal: Use Ohm's law to work out an LED's current, then have the Uno measure the voltage on A0 and print the same current.
parts:
  - {name: 470 Ohm resistor, kind: resistor}
  - {name: Red LED, kind: led}
  - {name: Multimeter}
safety: >-
  The current reading puts the meter's red lead in the mA socket, where the
  meter is nearly a plain wire. Never touch the probes straight across 5V
  and GND in that mode: it is a short circuit that blows the meter's fuse.
  Move the red lead back to the V socket after every current reading.
check:
  kind: plot
  run_ms: 2000
  value: current_ma
  samples: 3
  min: 5.5
  max: 7.5
  prompt: >-
    Open the serial plotter or monitor at 9600 baud and watch current_ma.
    Then measure the current with the meter in series with the LED and
    compare the two.
quiz:
  - question: A resistor has 3 V across it and is 470 Ohm. What current flows through it?
    choices: [About 0.64 mA, About 6.4 mA, About 64 mA]
    answer: 1
    why: I = V / R = 3 V / 470 Ohm = 0.0064 A, which is 6.4 mA.
  - question: You want 10 mA through a resistor that has 3 V across it. Which resistor?
    choices: [30 Ohm, 300 Ohm, 3000 Ohm]
    answer: 1
    why: R = V / I = 3 V / 0.010 A = 300 Ohm. The nearest kit value at or above it is 330 Ohm.
  - question: A0 reads 2.0 V at the junction of a 470 Ohm resistor (to 5V) and an LED (to GND). What is the current?
    choices: [About 4.3 mA, About 6.4 mA, About 10.6 mA]
    answer: 1
    why: The resistor has 5 V - 2.0 V = 3.0 V across it, and 3.0 V / 470 Ohm = 6.4 mA. Dividing A0's 2.0 V by 470 Ohm uses the LED's voltage, not the resistor's, and gives the wrong 4.3 mA.
---

## Learn

**Ohm's law** ties together the three words from lesson 1. For a resistor:

- V = I x R: the voltage across it is the current through it times its resistance.
- I = V / R: the current is the voltage across it divided by its resistance.
- R = V / I: the resistor you need for a current is the voltage it takes divided by that current.

Work in volts, amps and ohms, then turn amps into milliamps by multiplying by 1000.

A worked example: an LED on 5 V with a 2 V drop and a 470 Ohm resistor. The resistor takes 5 V - 2 V = 3 V, so I = 3 V / 470 Ohm = 0.0064 A, which is 6.4 mA. That is safe for the LED (rated 20 mA) and would be safe for an Uno pin too (rated 20 mA, 40 mA at most).

### Scene: ohms-law (volts: 3, ohms: 470)

The drawing works the same sum. Slide R to about 1k and the current roughly halves. Slide V up and it climbs in step.

The Uno can check that sum itself. Its pin `A0` is an **analog input**: `analogRead(A0)` measures the voltage on it and gives a number from 0 for 0 V to 1023 for 5 V. Put `A0` on the junction between the resistor and the LED, and it reads the LED's voltage. The resistor has the rest, 5 V minus that, across it, and Ohm's law gives the current.

### The deeper idea

Ohm's law is exact for a resistor and wrong for an LED. An LED's voltage hardly changes with its current, which is why it needs a resistor at all: the resistor is the part that obeys V = I x R, so it is the part that sets the current. Every LED sum in these lessons works the same way: take the LED's voltage off the supply, then divide what is left by the resistor.

The ADC (analog-to-digital converter) on the Uno measures against its own 5 V supply. If USB gives 4.9 V, then 1023 means 4.9 V, not 5 V. The sketch uses 5.0 in its sum, so its answer is a little off on a low supply. That is one reason the check accepts a range.

## Wire

- `5V` -> 470 Ohm resistor (yellow violet brown).
- Resistor's other leg -> LED long leg, and the same strip -> `A0`.
- LED short leg -> `GND`.

`A0` only measures, and takes almost no current, so it does not change the loop. A real red LED drops about 2.0 V here, which gives (5 V - 2.0 V) / 470 Ohm = 6.4 mA.

## Code

```cpp
float junctionVolts = analogRead(SENSE_PIN) * SUPPLY_VOLTS / 1023.0;
```

Turns the 0 to 1023 reading back into volts.

### Scene: adc (volts: 2, board: uno)

With 2.0 V on `A0` the reading is about 409, and the sketch turns it back: 409 x 5.0 / 1023 = 2.0 V. Slide the voltage and watch the reading follow, one step for every 5 mV or so.

```cpp
float resistorVolts = SUPPLY_VOLTS - junctionVolts;
float currentMa = resistorVolts / RESISTOR_OHMS * 1000.0;
```

The resistor sits between `5V` and `A0`, so its voltage is the difference. Dividing by its resistance is Ohm's law, and times 1000 gives milliamps.

```cpp
Serial.print("current_ma: ");
Serial.println(currentMa, 1);
```

A line such as `current_ma: 6.4` is a named value: the serial plotter draws it and the check reads it. The `1` prints one decimal place.

## Simulate

Run it and open the serial plotter: `current_ma` sits flat at about 6.7. The simulator's red LED drops 1.8 V plus 10 Ohm, so A0 reads about 1.87 V and the current is (5 V - 1.87 V) / 470 Ohm = 6.7 mA. A real LED drops a little more, so a real board prints about 6.4.

The check wants three readings of `current_ma`, every one from 5.5 to 7.5, which holds the simulator's 6.7, a real board's 6.4, and a USB supply anywhere from 4.75 V to 5.25 V.

## Build

Wire it, flash it and open the serial plotter at 9600 baud. Then measure the same current with the meter: unplug the LED's wire to `GND` and put the meter there, set to DC mA. The two numbers agree to within a few tenths of a milliamp. Measure the `5V` pin to `GND` as well; if it reads 4.8 V, put 4.8 in `SUPPLY_VOLTS` and the sketch comes closer still.

If `current_ma` reads about 10.6, `A0` is on the LED's short leg, at 0 V. If it reads 0, `A0` is on the `5V` side, or the LED is in backwards and no current flows.

## Try it

Three changes, each a chance to do the sum first. The first two swap the resistor and leave the code as it is, so the meter checks your sum. The third adds a line to the sketch.

## Done

You used V = I x R three ways, and the Uno measured a voltage on A0 and turned it into a current with the same law. Next, how to tell a resistor's value from its coloured bands, and a divider that proves it.
