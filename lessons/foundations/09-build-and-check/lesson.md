---
id: foundations-09
track: foundations
number: 9
title: Build and check a circuit well
board: uno
goal: Build a circuit in a safe order, check every rail with the meter before the parts go in, find a fault by measuring before changing anything, and keep notes, photos and numbered sketches.
parts:
  - {name: 330 Ohm resistor, kind: resistor}
  - {name: Red LED, kind: led}
  - {name: 100 Ohm resistor}
  - {name: Breadboard}
  - {name: Jumper wires}
  - {name: Multimeter}
safety: >-
  A resistor that turns a lot of power into heat gets hot enough to burn a
  finger, and so does a part wired the wrong way round. Unplug the board
  before you touch a part that might be warm, and before you move any wire.
  Keep the meter on volts, not mA, when the probes go across the supply.
check:
  kind: meter
  run_ms: 1000
  measure: volts
  between: [board.5V, board.GND]
  min: 4.75
  max: 5.25
  prompt: >-
    With only the two wires to the rails in, plug the Uno in. Meter on DC
    volts, red probe in the + rail, black in the - rail. Read the volts
    before any part goes on the board.
quiz:
  - question: Before the parts of a new circuit go in, what do you measure first?
    choices:
      - The current through each LED
      - The volts between the + and - rails, with nothing else in
      - The resistance of the USB cable
    answer: 1
    why: If the rails do not read about 5 V, nothing on them can work, and a reading near 0 V with the board plugged in warns of a short before any part is at risk.
  - question: A 100 Ohm resistor sits across 5 V. How much power does it turn into heat?
    choices: [About 0.05 W, About 0.25 W, About 2.5 W]
    answer: 1
    why: The current is 5 V / 100 Ohm = 0.05 A, and the power is 5 V x 0.05 A = 0.25 W, the whole rating of a quarter-watt resistor, so it runs hot.
  - question: A circuit does not work. You change three wires at once and then it works. What have you learned?
    choices:
      - Which of the wires was wrong
      - Nothing about which of the three changes fixed it
      - That all three wires were wrong
    answer: 1
    why: Any one of the three, or two of them together, could have been the fix. One change at a time, with a check after each, tells you which one mattered.
---

## Learn

The lessons so far built one circuit each. This one is about how to build any circuit so that it works the first time more often, and so that when it does not, you find out why quickly and safely.

A safe build has an order. Unplug the board. Wire the rails first, plug in, and measure them: about 5 V between the + and - rails, and nothing else on the board yet. Unplug again, put the parts in, check the wiring against the plan hole by hole, and only then plug in. Every change after that starts with unplugging.

### Scene: build-order (step: 1)

Step through the build. The board is unplugged at every step that moves a wire or a part, and plugged in only to measure the rails and to run the finished circuit. At step 3 the meter should read about 5 V between the rails.

When it does not work, **measure before you change anything**. A meter reading turns a guess into a fact: the rail voltage, then the volts across each part in the loop. A red LED that is lit has about 2 V across it. One that reads 0 V is shorted or has no current, and one that reads minus 5 V with the red probe on its long leg is in backwards.

### Scene: loop (volts: 5, ohms: 330, color: red, closed: yes)

Closed, the readouts are what a working loop measures: about 2 V across the LED and the rest across the resistor. Open the switch, a loose wire, and both parts read 0 V. The whole 5 V then sits across the gap, which is where the meter finds the fault.

Then change **one thing at a time**, and check after each change. When a big circuit fails, **divide and conquer**: check the half nearest the supply first, and if that half is right, the fault is in the other half. Each check halves what is left, so even 16 places to look take only 4 checks.

Parts get **hot** when they turn power into heat. The power in a part is its volts times its current, P = V x I, and an ordinary small resistor is rated for 0.25 W. A part that is too hot to touch is a fault, not a feature.

### Good practice

- Unplug the board before you move a wire or a part, and plug it in only when the wiring matches the plan.
- Measure the rails before any part goes in, and measure every supply rail first when something does not work.
- Measure before you change anything, then change one thing at a time and check again.
- Divide and conquer: check the half of the circuit nearest the supply, then the half of what is left.
- Work out the power in every resistor that carries more than a few milliamps, and keep it well under its rating.
- Touch a large metal object, such as a radiator or a grounded case, before you handle a chip, and keep chips in their foam or bag until you use them: a static spark you cannot feel can damage one.
- Have the sketch print what it expects and what it reads, so a wrong value stands out on the serial monitor.
- Save each working sketch as a new numbered version, `09_build_and_check_v2`, and never write over the last one that worked.
- Take a photo of the wiring when it works, and keep a note of what you changed and why. Label wires and rails with tape when a circuit has more than one supply.

### The deeper idea

Dividing the search in half each time is why it is so fast: a circuit with n places a fault could be needs about log2(n) checks, so 16 places take 4 checks and 1000 places take 10. The rule only works if every check is a real measurement with a known right answer, which is why the sketch printing what it expects helps as much as the meter does.

## Wire

- `5V` -> the + rail, and `GND` -> the - rail. Measure the rails now, before anything else goes in.
- + rail -> e10, by a short wire into the a10 to e10 strip.
- 330 Ohm resistor from e10 to i10, across the centre channel.
- LED long leg in h10, short leg in h11.
- The f11 to j11 strip -> the - rail.

The LED takes (5 V - 2 V) / 330 Ohm = 9.1 mA on a real board, and the resistor turns 3 V x 0.0091 A = 0.027 W into heat, a tenth of its rating.

## Code

```cpp
Serial.println("Version 1. Expect 5 V between the rails and about 9 mA through the LED.");
```

The sketch only prints what the circuit should do, with its version number. A sketch that says what it expects makes a wrong reading easy to see.

## Simulate

Run it and read the meter across the rails: 5 V. The LED lights at about 9.4 mA. The check reads the volts between the board's `5V` and `GND` and wants 4.75 to 5.25 V, which a USB supply and a real board both give.

## Build

Unplug the Uno, wire only the two rail wires, plug in and measure the rails. If they read 0 V, look at the two wires and the USB cable before anything else. Unplug, add the resistor and the LED, check each leg's hole against the Wire list, then plug in again. Take a photo of the board once the LED lights.

## Try it

Two exercises: the heat in a resistor that works hard, and a fault found by measuring before anything is moved.

## Done

You built a circuit in a safe order, measured the rails before the parts, found a fault with the meter before changing anything, and worked out the heat in a resistor. These habits carry into every lesson that follows. Next comes the Uno track, starting with code.
