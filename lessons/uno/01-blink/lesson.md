---
id: uno-01
track: uno
number: 1
title: Blink the built-in LED
plan: 1
board: uno
goal: Make the Uno's own LED on pin 13 blink once a second and print a line for every blink on the serial monitor.
parts: []
datasheet: Uno R3 schematic, the part that joins pin 13 (PB5 on the ATmega328P) to the LED marked L.
check:
  kind: serial
  run_ms: 2500
  lines: [Hello from the Uno., Blink 1, Blink 2]
  prompt: Open the serial monitor at 9600 baud. The L LED blinks once a second, and a new line appears with each blink.
quiz:
  - question: When does setup() run?
    choices:
      - Once, when the board powers on or is reset
      - Every time loop() finishes
      - Once a second
    answer: 0
    why: setup() runs once at the start. After it returns, loop() runs again and again for as long as the board has power.
  - question: ON_MS and OFF_MS are both 500. How many times a second does the LED blink?
    choices: [Twice, Once, 500 times]
    answer: 1
    why: One blink is 500 ms on plus 500 ms off, which is 1000 ms, so there is one blink a second.
  - question: What does the 9600 in Serial.begin(9600) set?
    choices:
      - How bright the LED is
      - The speed the board and the serial monitor talk at
      - How many lines the board can print
    answer: 1
    why: It is the baud rate, 9600 bits a second. The serial monitor has to be set to the same speed, or it shows nonsense.
---

## Learn

A **sketch** is the program you write for the board. Every sketch has two parts. `setup()` runs once, when the board powers on or you press reset. `loop()` runs after it, again and again, for as long as the board has power. Things you do once (set a pin up, start the serial port) go in `setup()`. The job the board keeps doing goes in `loop()`.

A **pin** is one of the numbered metal sockets along the edge of the board. The chip on the board, the ATmega328P, can set each pin to 5 V or to 0 V. `pinMode(13, OUTPUT)` tells the chip that pin 13 drives something. `digitalWrite(13, HIGH)` puts 5 V on it and `digitalWrite(13, LOW)` puts 0 V on it. The Uno already has a small LED wired to pin 13 on the board, marked **L**, so this lesson needs no parts at all.

### Scene: pinout (pins: D13)

Pin 13 is the lit one. The L LED is joined to it on the board, so it is the only pin this sketch drives. Pins 0 and 1 carry the USB serial link, so leave them free.

`delay(500)` makes the chip wait 500 milliseconds (ms), half a second, doing nothing else. On, wait, off, wait, and `loop()` starts again: that is a blink.

The board can also send text back to the computer over the USB cable. `Serial.begin(9600)` starts that link at 9600 **baud**, which means 9600 bits a second. `Serial.println("text")` sends a line. The **serial monitor** on the computer shows those lines, as long as it is set to the same 9600 baud.

### Scene: serial (byte: H, baud: 9600)

This is the letter H of `Hello`, one **frame** on the wire: a start bit, the eight bits of the letter lowest first, then a stop bit. At 9600 baud each bit lasts about 104 microseconds. A monitor set to another speed cuts the line up at the wrong times and shows nonsense.

### Good practice

- Name every pin once, at the top, as a constant such as `LED_PIN`, so the wiring and the code say the same thing and a move to another pin is a one-line change.
- Set the serial monitor to the same speed as `Serial.begin`, 9600 here: at any other speed the text comes out as noise.
- Have the sketch print what it is doing, so you can see it is running even when the LED is somewhere you cannot see.
- Save each sketch that works as a new numbered folder, `01_blink`, then `01_blink_v2`, and never write over the last one that worked.

### The deeper idea

On the Uno R3, pin 13 drives a small amplifier chip that lights the L LED through its own resistor, so the LED takes almost no current from the pin. The Nano wires the LED and its resistor straight to the pin. The chip calls the pin PB5: bit 5 of port B. `digitalWrite` looks the pin number up in a table, finds that port and bit, and sets it. That lookup takes a few microseconds, which is far too quick to see on an LED.

`blinks` is declared outside `loop()`. A variable declared inside `loop()` is made fresh on every pass and would count to 1 forever. One declared outside keeps its value for as long as the board runs.

## Wire

Nothing to wire. Plug the Uno into the computer with its USB cable. The cable powers the board, carries the program onto it, and carries the serial text back.

The L LED sits next to pin 13 on the Uno, and near the USB socket on the Nano. Its resistor is already on the board, so pin 13 is safe to blink with nothing on it.

## Code

```cpp
pinMode(LED_PIN, OUTPUT);
```

A pin starts as an input when the board powers on. This makes pin 13 an output, so it can drive the LED. `LED_PIN` is `LED_BUILTIN`, the name the board's core library gives pin 13 on the Uno.

```cpp
digitalWrite(LED_PIN, HIGH);
delay(ON_MS);
digitalWrite(LED_PIN, LOW);
delay(OFF_MS);
```

5 V for 500 ms, then 0 V for 500 ms. That is one blink a second.

```cpp
blinks++;
Serial.print("Blink ");
Serial.println(blinks);
```

`blinks++` adds one to the count. `print` sends text and stays on the same line, `println` sends text and ends the line, so this prints `Blink 1`, then `Blink 2`, and so on.

## Simulate

Run it. The L LED on the drawn board blinks once a second, and the serial panel shows `Hello from the Uno.` and then a new `Blink` line for each blink. Change `ON_MS` to 100 and run it again: the LED gives a short flash and a long gap.

### Scene: timing (pins: D13, from_ms: 0, to_ms: 2500)

The L LED's pin, drawn from the run: high for `ON_MS` (500 ms), then low for `OFF_MS` (500 ms), so each blink takes one second.

The check runs the sketch for 2.5 s and looks for the hello line, then `Blink 1` (printed at 1 s) and `Blink 2` (at 2 s).

## Build

Plug in the Uno and flash the lesson. The L LED starts blinking within a second or two. Open the serial monitor at 9600 baud to see the lines. Each time you open it, the board resets, so the count starts again from 1.

If the serial monitor shows strange characters, its speed is not 9600. If the upload fails, check that the right port is chosen and that no other program has the port open.

## Try it

Three changes to the same sketch: a different speed, a pattern, and a blink that stops. Each has its own check.

## Done

You wrote a sketch with `setup()` and `loop()`, drove a pin with `digitalWrite`, timed it with `delay`, and printed to the serial monitor. Next, you wire your own LED on a breadboard to pin 9 and make it fade.
