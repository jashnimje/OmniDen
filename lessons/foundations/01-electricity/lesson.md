---
id: foundations-01
track: foundations
number: 1
title: Voltage, current and a closed loop
board: uno
goal: Light an LED from the Uno's 5V pin through a resistor, with no code, and measure the current that flows round the loop.
parts:
  - {name: 330 Ohm resistor, kind: resistor}
  - {name: Red LED, kind: led}
  - {name: Multimeter}
safety: >-
  The current reading puts the meter's red lead in the mA socket, where the
  meter is nearly a plain wire. Never touch the probes straight across 5V
  and GND in that mode: it is a short circuit that blows the meter's fuse.
  Move the red lead back to the V socket after every current reading.
check:
  kind: meter
  run_ms: 1000
  measure: current_ma
  through: led1
  min: 7.5
  max: 11
  prompt: >-
    Set the meter to DC mA, red lead in the mA socket. Unplug the wire from the
    LED's short leg to GND, then put the meter in its place: red probe on the
    short leg, black probe on GND. The LED lights again. Read the current.
quiz:
  - question: What has to be true for any current to flow?
    choices:
      - The wires must be red and black
      - There must be a closed loop from the supply back to it
      - The resistor must be next to the 5V pin
    answer: 1
    why: Current is charge moving round a loop. Open the loop anywhere and it stops everywhere at once.
  - question: The LED drops 2 V and the resistor is 330 Ohm. How much current flows on 5 V?
    choices: [About 0.9 mA, About 9 mA, About 90 mA]
    answer: 1
    why: The resistor has 5 V - 2 V = 3 V across it, and 3 V / 330 Ohm = 0.0091 A, about 9.1 mA.
  - question: Why does the LED need a resistor in the loop?
    choices:
      - Without one, nothing limits the current and the LED burns out
      - The resistor makes the light a nicer colour
      - The LED only works when something is connected to each leg
    answer: 0
    why: An LED lets almost any current through once it has its forward voltage. The resistor is the only thing that sets the current.
---

## Learn

Electricity is charge moving through a wire. Three words describe it.

**Voltage** is the push. It is measured in volts (V) between two points, the way a height is measured between two levels. The Uno's `5V` pin sits 5 V above its `GND` (ground) pin, which is the 0 V level every other voltage is measured from.

**Current** is how much charge flows past a point each second. It is measured in amps (A), and small currents in milliamps: 1 mA is a thousandth of an amp. An LED needs about 5 to 20 mA.

**Resistance** is how hard a part makes it for current to flow. It is measured in ohms. A resistor is a part made to have one known resistance, such as 330 Ohm.

Current only flows round a **closed loop**: out of the `5V` pin, through every part, and back into `GND`. Break the loop anywhere and the current stops everywhere, at the same moment. That is all a switch does.

An **LED** (light-emitting diode) lets current through one way only, from its long leg (the **anode**) to its short leg (the **cathode**). Once current flows, the LED holds a nearly fixed voltage across itself, its **forward voltage**: about 2 V for a red LED. Above that it lets almost any current through, so on its own across 5 V it would burn out in a moment. The resistor in the loop takes the rest of the voltage and sets the current.

### Scene: loop (volts: 5, ohms: 330, color: red, closed: yes)

This is the lesson's loop with a switch in it. Open the switch: the current stops in every part at once and the LED goes dark. Close it, and the two voltage readouts add up to the 5 V supply. The drawing uses the simulator's red LED, which takes a little under 2 V.

### The deeper idea

The loop shares out the 5 V. The LED takes its 2 V, so the resistor has 5 V - 2 V = 3 V across it. A resistor's current is its voltage divided by its resistance.

### Scene: ohms-law (volts: 3, ohms: 330)

3 V / 330 Ohm = 0.0091 A, which is 9.1 mA. The same current flows through the LED, because there is only one path. Slide the resistance up and the current falls. The next lessons put a name to that sum: Ohm's law.

## Wire

- `5V` -> 330 Ohm resistor (orange orange brown).
- Resistor's other leg -> LED long leg (the anode).
- LED short leg (the cathode, on the flat side of the rim) -> `GND`.

No pin on the Uno is used. The board is only a 5 V supply here, the same as a battery would be. A real red LED takes (5 V - 2 V) / 330 Ohm = 9.1 mA, well inside its 20 mA rating.

## Code

```cpp
Serial.println("The LED is lit by the 5V pin, not by code.");
```

The sketch only prints this line. The `5V` pin is on whenever the board has power, so the LED lights even before the sketch starts, and stays lit with any sketch on the board.

```cpp
void loop() {
}
```

Every sketch has `setup()` and `loop()`, even one with nothing to repeat.

## Simulate

Run it. The LED lights at once, and the serial monitor shows the one line. The simulator's meter reads about 9.4 mA through the LED. Its red LED drops a little less than a real one (1.8 V, plus 10 Ohm inside it), so it reads (5 V - 1.8 V) / (330 Ohm + 10 Ohm) = 9.4 mA, where a real one reads about 9.1 mA.

The check reads the meter's current through the LED and wants 7.5 to 11 mA, a range that holds the simulator's 9.4 mA and a real board's 9.1 mA, with room for a 5 % resistor and a USB supply a little under 5 V.

## Build

Push the resistor and the LED into the breadboard and run jumper wires to `5V` and `GND`. Plug the Uno into USB. The LED lights before you flash anything; flash the lesson anyway so the check can read the serial port. Flashing copies the lesson's program onto the board over the USB cable; the Uno track's first lesson explains it.

If the LED stays dark, it is most likely in backwards: turn it round, which does it no harm at 5 V through a resistor. Then check that every wire is pushed fully into its hole.

To measure the current, the meter has to become part of the loop. Unplug the wire from the LED's short leg, set the meter to DC mA with the red lead in the mA socket, and touch the probes where the wire was. Move the red lead back to the volts socket when you finish.

## Try it

Three changes to the loop. Each has its own check.

## Done

You built a closed loop from the 5V pin to GND, saw that an LED needs a resistor to set its current, and worked out that current from the voltage the resistor takes. Next, the breadboard: which holes are joined inside it, so a loop can be built without twisting wires together.
