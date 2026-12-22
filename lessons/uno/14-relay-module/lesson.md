---
id: uno-14
track: uno
number: 14
title: A relay module clicks an LED
plan: 14
board: uno
goal: Switch a separate circuit, an LED on 5 V or a 12 V load, through a relay module driven by pin 7, and explain what the module's parts protect.
parts:
  - {name: 5 V relay module, kind: relay_module}
  - {name: LED, kind: led}
  - {name: 1 kOhm resistor, kind: resistor}
safety: >-
  This track never wires mains (230 V or 120 V AC). The relay is rated for
  250 V AC, but a breadboard, jumper wires and the module's bare screw
  terminals are not, and mains can kill. Switch only the board's 5 V here,
  or a 12 V DC adapter at most, and unplug the adapter before you touch the
  relay's terminals. Never wire a relay coil straight to a pin: it takes
  more current than the pin can give, and its switch-off spike can destroy
  the pin.
datasheet: The datasheet of the relay on the module (SRD-05VDC-SL-C on most 5 V modules), the coil table and the contact rating.
check:
  kind: pin
  run_ms: 2600
  expect:
    - {pin: D7, at_ms: 500, level: low}
    - {pin: D7, at_ms: 1500, level: high}
    - {pin: D7, at_ms: 2400, level: low}
  prompt: >-
    The relay clicks once a second. The LED on its contacts lights while the
    relay is on, and the module's own small LED lights with it.
quiz:
  - question: The module's input is active low. Which line turns the relay on?
    choices: ["digitalWrite(7, HIGH);", "digitalWrite(7, LOW);", "analogWrite(7, 128);"]
    answer: 1
    why: LOW lets current flow from the module's VCC through its optocoupler into the pin, and that switches the relay on.
  - question: Why does the coil need a transistor instead of a pin?
    choices:
      - It takes about 71 mA, well over a pin's 20 mA, and its switch-off spike can destroy the pin
      - It only works on 12 V
      - A relay only works with AC
    answer: 0
    why: 5 V across a 70 Ohm coil is 5 / 70 = 0.071 A. The transistor carries that current and the pin only has to turn the transistor on.
  - question: The relay is printed 10A 250VAC. Does that make it safe to switch mains on a breadboard?
    choices:
      - Yes, the rating covers it
      - No, the breadboard, wires and open terminals are not rated or covered for mains
      - Yes, as long as the load takes less than 10 A
    answer: 1
    why: The rating is the relay's contacts alone. Everything around them, and your fingers, would be at mains voltage.
---

## Learn

A pin can give 20 mA at 5 V. A lamp, a pump or a 12 V LED strip needs more, or a different voltage, or both. A **relay** is a switch worked by a magnet: current through its **coil** pulls a metal arm over with a click, and the arm joins two contacts that belong to a completely separate circuit. The board's circuit and the load's circuit never touch.

The relay has three contact terminals:

- **COM**, common: the arm itself.
- **NO**, normally open: joined to COM only while the coil has current.
- **NC**, normally closed: joined to COM while the coil has no current.

Its top carries the ratings, such as `10A 250VAC` and `10A 30VDC`: the most current and voltage its contacts can switch. They are the contacts' limits, not a promise that the wiring around them is safe. This track switches 5 V and 12 V only.

The coil of a 5 V relay is about 70 Ohm, so it takes 5 V / 70 Ohm = 71 mA, far over a pin's 20 mA. A **transistor** does the heavy lifting: a small current from the pin into its base lets the big coil current through, as lesson 12 did for the buzzer. When the transistor turns off, the coil's magnetic field collapses and pushes the current on for a moment, and the coil's voltage jumps as high as it needs to, easily tens of volts. A **flyback diode** across the coil, pointing back to the coil's + side, gives that current a loop to die away in, so the spike never reaches the transistor.

### Scene: relay (volts: 5, coil: 70)

The coil takes its 71 mA and pulls the contact closed. Turn the coil off with the diode in place: the kick is held to 5.7 V. Then take the diode out and turn it off again to see the spike the transistor would get.

A **relay module** has all of this on one small board: the relay, the transistor, the flyback diode, a small LED that shows when the relay is on, and an **optocoupler**. The optocoupler is an LED and a light sensor in one sealed package. The board lights the LED, the light switches the sensor, and the sensor turns on the transistor, so the input side reaches the coil side by light alone.

### The deeper idea

The module's input is **active low**: the optocoupler's LED sits between the module's VCC and the IN pin, so current flows when IN is LOW. On a typical module that current runs through a 1 kOhm resistor, the optocoupler's LED (about 1.2 V) and the indicator LED (about 2 V): (5 V - 1.2 V - 2 V) / 1000 Ohm = 1.8 mA, an easy load for a pin. HIGH, or a pin left as an input, means no current and the relay off.

The **JD-VCC jumper** picks where the coil's power comes from. With the jumper on, JD-VCC is joined to VCC, and the board's 5 V feeds both the optocoupler and the coils. A 2-channel module then takes up to 2 x 71 = 142 mA from the 5V pin, which USB can give. With the jumper off, a separate 5 V supply feeds JD-VCC and the GND beside it, the board connects only VCC and IN, and the two sides share no wire at all. That is full isolation, which matters once the load side is noisy or at a higher voltage.

## Wire

Input side, with the JD-VCC jumper on:

- Module VCC -> 5V.
- Module GND -> GND.
- Module IN1 -> pin 7.

Contact side, a load on the board's own 5 V:

- Relay COM -> 5V.
- Relay NO -> 1 kOhm resistor -> LED long leg (the anode).
- LED short leg (the cathode) -> GND.

Pin 7 is a plain digital pin with no serial, PWM or interrupt job, so using it takes nothing away from later lessons. The LED takes (5 V - 2 V) / 1000 Ohm = 3 mA, plenty to see. The screw terminals take the bare end of a jumper wire: loosen the screw, push the wire in under the plate, and tighten it.

For a 12 V load, unplug everything, then wire COM to the + of a 12 V DC adapter and the LED's cathode to the adapter's -, with the same 1 kOhm resistor. The LED then takes (12 V - 2 V) / 1000 Ohm = 10 mA, and the resistor turns 10 mA x 10 V = 0.1 W into heat, inside a common 0.25 W resistor's rating.

## Code

```cpp
const int RELAY_ON = LOW;
const int RELAY_OFF = HIGH;
```

Two names for the module's backwards logic, so the rest of the sketch says what it means.

```cpp
digitalWrite(RELAY_PIN, RELAY_OFF);
pinMode(RELAY_PIN, OUTPUT);
```

Writing HIGH to a pin that is still an input turns on its pull-up. The `pinMode` then makes it an output that is already HIGH. In the other order the pin is LOW for a few microseconds. That is too short to move the relay's arm, but put anything slow between the two lines and the relay clicks on at every reset, and a relay that switches a pump or a lock should not.

```cpp
digitalWrite(RELAY_PIN, RELAY_ON);
Serial.println("Relay on");
delay(HOLD_MS);
```

On for a second, then off for a second. A relay's contacts are rated for about 100 000 switchings at full load. Clicking a full load once a second would use that up in 100 000 / 86 400 = 1.2 days, so in a real build switch a relay only when the load needs to change.

## Simulate

The module sits beside the breadboard with the LED on its NO contact. Run it and watch the module: each time pin 7 goes LOW, its input LED lights, the coil takes about 71 mA from 5V, not from the pin, and 10 ms later the contact closes and the LED on it lights. Pin 7 itself only sinks the input's couple of milliamps. When pin 7 goes HIGH the contact opens again.

### Scene: timing (pins: D7, from_ms: 0, to_ms: 2600)

Pin 7 in the lesson's run. It is LOW, relay on, for the first second, then HIGH, relay off, for the next. Low means on because the input is active low.

The check expects pin 7 LOW while the relay is on and HIGH while it is off. On the real board it also asks whether the relay clicks and the LED on its contacts lights.

## Build

Wire the input side first, flash the lesson, and listen: the relay clicks once a second and the module's small LED blinks with it. Then unplug the USB cable, wire the contact side, and plug it back in. The LED on the contacts now blinks too.

If the module's LED blinks but the relay never clicks, the coil is short of power: check the JD-VCC jumper is on. If the relay clicks but your LED stays dark, check that the LED's wire is on NO, not NC, and that the LED is the right way round. If the relay is on whenever the sketch says off, your module's input is set to active high, which some modules allow with a jumper marked H and L: move the jumper to L, or swap `RELAY_ON` and `RELAY_OFF`.

## Try it

Two changes: one moves the LED to the other contact, so it has its own circuit, and one switches the relay from the serial monitor.

## Done

You switched a separate circuit through a relay module, set its active-low input to off before it could twitch, and saw why the coil needs a transistor, a flyback diode and, for full isolation, the JD-VCC jumper off. Next, a phone switches the LED over Bluetooth.
