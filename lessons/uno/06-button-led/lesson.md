---
id: uno-06
track: uno
number: 6
title: A button turns the LED on
plan: 6
board: uno
goal: Read a push button on pin 2 and light the LED on pin 9 while it is held.
parts:
  - {name: Push button, kind: button}
  - {name: LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
datasheet: ATmega328P datasheet, "Ports as General Digital I/O" in the I/O-Ports chapter, the part on the pull-up resistor.
safety: Keep the 220 Ohm resistor in series with the LED. Without it the LED pulls more than the pin's 40 mA limit and the LED or the pin can be damaged.
check:
  kind: pin
  run_ms: 1500
  steps:
    - {at_ms: 500, press: btn}
    - {at_ms: 1000, release: btn}
  expect:
    - {pin: D9, at_ms: 400, level: low}
    - {pin: D9, at_ms: 700, level: high}
    - {pin: D9, at_ms: 1300, level: low}
  prompt: Hold the button down. The LED lights while you hold it and goes out when you let go.
quiz:
  - question: With INPUT_PULLUP, what does digitalRead return while the button is held?
    choices: [HIGH, LOW, It changes at random]
    answer: 1
    why: The button joins the pin to GND, which beats the weak pull-up, so the pin reads LOW.
  - question: Why does a pin need a pull-up or pull-down when it reads a button?
    choices:
      - So the button does not wear out
      - So the pin is at a known level while the button is open
      - So the pin can give more current
    answer: 1
    why: With the button open and nothing else on the pin, it floats and picks up noise. The pull-up holds it at 5 V.
  - question: The internal pull-up is about 35 kOhm. How much current flows through it while the button is held?
    choices: [About 0.14 mA, About 14 mA, About 140 mA]
    answer: 0
    why: 5 V across 35 kOhm is 5 / 35000 = 0.000143 A, about 0.14 mA. Holding a button costs almost nothing.
---

## Learn

A pin set to `OUTPUT` drives a part. A pin set to `INPUT` does the opposite: it reads whether the voltage on it is high (near 5 V) or low (near 0 V), and `digitalRead` gives back `HIGH` or `LOW`.

A push button only joins its two legs while you press it. Wire one leg to pin 2 and the other to GND, and pressing it pulls pin 2 to 0 V. When you let go, nothing is connected to the pin at all. A pin with nothing on it is **floating**: it reads whatever noise is nearby, and can flip between `HIGH` and `LOW` on its own.

The fix is a **pull-up resistor**: a weak resistor from the pin to 5 V. With the button open, the pull-up holds the pin at 5 V, so it reads `HIGH`. With the button pressed, the button joins the pin straight to GND, which wins easily over the weak resistor, so it reads `LOW`. The ATmega328P has a pull-up of about 35 kOhm inside every pin, and `pinMode(2, INPUT_PULLUP)` switches it on, so you need no resistor of your own.

### Scene: pull (mode: up, ohms: 35k, pressed: no)

Press the button in the drawing and the pin drops from 5 V to 0 V, so `digitalRead` goes from `HIGH` to `LOW`. Switch the mode to none and let go: with nothing holding it, the pin floats.

That makes the button **active low**: pressed is `LOW`. It feels backwards at first, and it is the most common way to wire a button.

### Good practice

- An input never floats: give it a pull-up or a pull-down, the pin's own `INPUT_PULLUP` where it will do.
- Wire a button between the pin and GND with the pull-up on, so pressed reads `LOW` and there is no extra resistor to forget.

### The deeper idea

While the button is held, current flows from 5 V through the pull-up and the button to GND. By Ohm's law that is 5 V / 35000 Ohm = 0.14 mA, so the pull-up costs almost nothing. A stronger pull-up (a smaller resistor) resists noise better and wastes more current. 10 kOhm is a common choice on a long wire.

## Wire

- Pin 2 -> one leg of the button.
- The button's other leg -> GND.
- Pin 9 -> 220 Ohm resistor -> LED long leg (the anode).
- LED short leg (the cathode, the flat side of the rim) -> GND.

Each leg of the button you use needs a strip of its own, or the button is shorted out. The drawn button has two legs in two strips. A real four-legged button sits best across the middle gap of the breadboard. It joins its legs in pairs, so use two legs on opposite corners and you always get the switching pair.

The LED takes (5 V - 2 V) / 220 Ohm = 13.6 mA on paper, about 12 mA on a real board, which is inside the pin's 20 mA rating.

## Code

```cpp
pinMode(BUTTON_PIN, INPUT_PULLUP);
```

Turns on the pin's own pull-up, so the open button reads `HIGH`.

```cpp
bool pressed = digitalRead(BUTTON_PIN) == LOW;
digitalWrite(LED_PIN, pressed ? HIGH : LOW);
```

`loop()` runs thousands of times a second, so the LED follows the button with no delay you could see. `pressed` turns the active-low reading into a plain yes or no, so the rest of the code reads the right way round. `pressed ? HIGH : LOW` gives `HIGH` when `pressed` is true and `LOW` when it is false.

## Simulate

Run it, then hold the button down. The LED lights while it is held. Turn the pull-up off (change `INPUT_PULLUP` to `INPUT`) and run it again: the simulator flags pin 2 as a floating input, because nothing holds it at a level while the button is open.

The check presses the button at 0.5 s, lets go at 1 s, and reads pin 9 before, during and after.

### Scene: timing (pins: D2 D9, from_ms: 0, to_ms: 1500)

Pin 2 sits high and drops low while the check holds the button, from 0.5 s to 1 s. Pin 9 does the opposite at the same moments: that is active low turned the right way round by `pressed`.

## Build

Wire it on the breadboard, then flash the lesson to the board. Hold the button and watch the LED. If the LED stays on all the time, the button is turned so both legs you used are always joined: turn it a quarter turn.

## Try it

Three changes. The third adds a second button, so it has a circuit of its own. Each has its own check.

## Done

You read a digital input, used the pin's own pull-up so the pin never floats, and handled a button that reads `LOW` when pressed. Next, the button toggles the LED, which needs the code to remember what it did and to ignore the contacts bouncing.
